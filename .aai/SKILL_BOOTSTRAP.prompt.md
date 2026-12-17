# Bootstrap Skill - Dynamic AAI Skills

## Goal
Detect project architecture and generate project-specific `aai-*` skills that are:
- directly visible to Claude (`.claude/skills/`)
- preserved by `aai-sync` (target-only skill folders are not removed)
- discoverable for Codex and Gemini via local index files
- concrete, idempotent, and safe for already configured projects

## Default Path

Use the deterministic generator first:

```bash
./.aai/scripts/aai-bootstrap.sh . --dry-run
powershell -NoProfile -File .aai/scripts/aai-bootstrap.ps1 . --dry-run
```

Review the dry-run summary. If it is acceptable:

```bash
./.aai/scripts/aai-bootstrap.sh .
powershell -NoProfile -File .aai/scripts/aai-bootstrap.ps1 .
```

Both launchers run one Node module and need Node.js 22 or later; they refuse without it.

If `.aai/scripts/aai-bootstrap.sh` is missing, stop and report:
"aai-bootstrap generator not found - expected .aai/scripts/aai-bootstrap.sh. Run aai-sync/update first."

## What the Generator Detects

The generator scans repository evidence for:
- package managers and manifests (`package.json`, lockfiles, `pyproject.toml`, `Cargo.toml`, `go.mod`, `pom.xml`, Gradle files)
- task runners (`Makefile`, `justfile`)
- test frameworks (`playwright.config.*`, `cypress.config.*`, `jest.config.*`, `vitest.config.*`, `pytest.ini`, language defaults)
- build/lint toolchain (`vite.config.*`, `webpack.config.*`, `tsconfig.json`, `Dockerfile`, ESLint/Biome/Ruff configs); a legacy `.eslintrc*` with no eslint installed in the project gets `npx eslint@8 .`, because ESLint 9 and later ignore eslintrc
- Python scratchpad support (`pyproject.toml`, `requirements.txt`, `poetry.lock`, `uv.lock`, `setup.cfg`, `setup.py`) for optional pydantic-monty guidance
- deploy paths (`wrangler.toml`, `vercel.json`, `netlify.toml`, deploy/publish/release scripts)
- CI/CD hints (`.github/workflows/`)
- authentication signals for E2E tests

## Generated Outputs

The generator may create/update:
- `.claude/skills/aai-test-e2e/SKILL.md` (only if an E2E command is detected)
- `.claude/skills/aai-test-unit/SKILL.md` (only if a unit test command is detected)
- `.claude/skills/aai-build/SKILL.md` (only if a build/typecheck command is detected)
- `.claude/skills/aai-lint/SKILL.md` (only if a lint/static-check command is detected)
- `.claude/skills/aai-python-monty/SKILL.md` (only if a Python project is detected; optional scratchpad, not final validation)
- `.claude/skills/aai-deploy/SKILL.md` (only if a deploy path is detected)
- `.claude/skills/AAI_DYNAMIC_SKILLS.md`
- `.codex/skills.local/README.md`
- `.gemini/skills.local/README.md`
- `.gitignore` cache-path hygiene entries

## Leak-safe Test Commands (SPEC-0009)

Generated `aai-test-unit` / `aai-test-e2e` skills route their detected command
through the process-group wrapper (Windows: `powershell -NoProfile -File .aai/scripts/aai-run-tests.ps1 <cmd>`; POSIX: `bash .aai/scripts/aai-run-tests.sh <cmd>`) rather
than invoking `vitest`/`playwright` directly. The wrapper runs the command in a
killable process group with an inline timeout (default 300s → exit 124) so a
suite that leaks open handles cannot orphan a hung `vitest`/`esbuild` tree; it is
vendored under `.aai/scripts/` by `aai-sync`, so the path resolves in the target.
When Vitest is detected, bootstrap also emits leak-safe config guidance
(`pool: 'forks'`, `maxForks: 2`, `teardownTimeout`) — WITHOUT overwriting an
existing user Vitest config. The loop additionally reaps this-workspace survivors
after a test-running tick with the workspace+etime-scoped
`.aai/scripts/aai-reap-tests.sh` (POSIX) / `powershell -NoProfile -File .aai/scripts/aai-reap-tests.ps1` (Windows) (never a global `pkill -f vitest`).

## Safety Rules

- Never manually overwrite an existing dynamic skill file.
- The generator never replaces an unmarked file unless `--force` is passed: it writes the other files, lists the kept ones under `Not written` and exits 1.
- Use `--force` only after explicit user confirmation and only for the listed conflict paths.
- Do not delete existing skills.
- Do not write dynamic skills into `.claude/skills.local/`.
- Do not fabricate commands. If no concrete command is detected, leave that skill skipped and report why.
- Do not store real passwords, API keys, session cookies, or tokens in `SKILL.md` or committed docs.
- Treat `aai-python-monty` as an optional pre-implementation scratchpad only. A Monty pass never replaces repository tests, lint, typecheck, or validation evidence.
- In generated Monty guidance, expose only narrow host functions. Never expose shell execution, unrestricted filesystem access, environment variables, network access, tokens, or secrets.

## Authentication Handling

When E2E tooling and auth signals are detected, generated E2E skills include a prerequisites section.

Credential policy:
- Prefer non-secret references such as env var names from `.env.e2e`, `.env.test`, or `.env.testing`.
- If `docs/knowledge/FACTS.md` already has `## Test Credentials`, reference that section.
- If no safe reference exists, ask the user one question in their language:
  "The app uses authentication. Which non-secret credential reference should E2E tests use? Provide env var names or say 'skip'."
- If the user provides actual secret values, do not write them to files. Ask for env var names or a secret-manager reference instead.

## Git platform

Bootstrap records the git host in `docs/ai/pr-config.yaml` (`platform: github|azure|unknown|none`) and reports CLI auth. It never overwrites a differing value: a `MISMATCH` (exit 6) is relayed, not fixed.
- POSIX: `node .aai/scripts/platform.mjs record`
- PowerShell: `node .aai/scripts/platform.mjs record`
- After a real origin change only: add `--force`.

## Report Results

Final output must include:
- detected architecture summary
- auth note if auth was detected
- generated/updated file list
- skipped skill list with reasons
- the `Not written` paths, with both choices (keep them, or `--force` for exactly those)
- git platform and auth lines (RECORDED/UNCHANGED/MISMATCH, AUTH)
- the `Technology contract:` line when the summary prints one (docs/TECHNOLOGY.md is still the template seed; run TECH_EXTRACT)
- ready-to-use commands, for example `/aai-test-e2e`, `/aai-test-unit`, `/aai-build`, `/aai-lint`, `/aai-python-monty`

## Technology contract

Only when the summary printed the `Technology contract:` block, end with one menu: `Run /aai-tech now (Recommended)` follows `.aai/TECH_EXTRACT.prompt.md`; `Later` ends here.

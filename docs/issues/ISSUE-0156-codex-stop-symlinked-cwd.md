---
id: codex-stop-symlinked-cwd
type: issue
number: 156
status: done
links:
  pr:
    - 710
  commits: []
---

# Codex Stop hook never continues a ride when the project path has a symlink

## Summary
- `ride-status stop` compares the Codex event `cwd` with `--root` as text, but `codex-hook.mjs` passes `--root` as the resolved real path. When the project is reached through a symlink, the two never match. The Stop check then yields `cwd_mismatch` and the ship ride does not continue.

## Type
- bug

## Impact
- Who/what is affected: anyone using the opt-in Codex Stop continuation (`codex-hook.mjs`) on a project path that goes through a symlink. Examples: anything under macOS `/var` or `/tmp`, a symlinked `~/Projects`, a mounted workspace link. The ride stops silently after an armed and ready turn, with no message.
- Same cause in the suite: TEST-5108 "actual Codex hook payload arms one turn and fails closed" fails on every macOS machine with `SyntaxError: Unexpected end of JSON input` (`os.tmpdir()` is `/var/folders/...`, a symlink to `/private/var/...`). It passes on Linux CI, where `/tmp` is not a symlink.
- Severity/priority: medium (a feature quietly does nothing; it fails closed, so it is not a safety issue).

## Current Behavior
- `codex-hook.mjs` sets `root = fs.realpathSync(process.cwd())` and runs `ride-status.mjs stop --root <root>`. `stopDecision` then checks `path.resolve(event.cwd) !== path.resolve(o.root)`. `path.resolve` does not follow symlinks, so `/var/...` against `/private/var/...` returns `{"decision":"yield","reason":"cwd_mismatch"}`. The hook prints nothing.

## Expected Behavior
- The two paths are equal when they name the same physical directory, so a symlinked cwd gets `{"decision":"block",...}`. A cwd that is really different, or missing, still yields `cwd_mismatch`.

## Steps to Reproduce (if applicable)
1) On macOS, in a clean checkout of origin/main (78aeee00): `env -u AAI_ROLE bash tests/skills/test-aai-operator-experience.sh test_5108_codex_stop`. The test fails at the `arm('t2')` Stop.
2) The same test with `TMPDIR=$(realpath $TMPDIR)` passes, which isolates the cause to the symlink.
3) Instrumenting `codex-hook.mjs` shows `ride-status stop` returning `{"decision":"yield","reason":"cwd_mismatch"}`.

## Verification
- Command(s) and expected results:
  - `env -u AAI_ROLE bash tests/skills/test-aai-operator-experience.sh test_5108_codex_stop` passes on macOS with both the default and the resolved TMPDIR.
  - The new TEST-5108 case, an event cwd reached through an explicit symlink, fails before the fix on any OS, Linux included, and passes after it. A cwd that is really foreign or missing still yields `cwd_mismatch`.

## Constraints / Risks
- Known risks or constraints: realpath on both sides. A cwd that cannot be resolved (missing) counts as a mismatch. An empty cwd still resolves to the process cwd, as before.
- Secrets preflight results (if any secret referenced): none.

## Confirmed Scope
Confirmed by: owner, 2026-12-13

### Will do
- Compare the physical (realpath) directories in `ride-status.mjs` `stopDecision`.
- Add a TEST-5108 regression case that uses an explicit symlink, plus negative checks for a foreign cwd and a missing one.

### Won't do
- No change to `codex-hook.mjs` and no other behaviour of the Stop path. That includes keeping the current handling of an empty event cwd.
- No change to how the suite isolates HOME or the environment, because the cause was not the environment.

### Behaviour changes
- Codex Stop continuation now works for projects reached through a symlink. Previously it yielded silently.

## Notes
- Leads ruled out by measurement: HOME, `~/.codex` or `~/.aai` config, the autonomy setting, and timing. The failure follows `TMPDIR` alone.

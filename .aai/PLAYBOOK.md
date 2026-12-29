# AI Operating Playbook (Canonical)

This repository follows an explicit, agent-compatible operating model.

## Invariants
- Exactly ONE canonical workflow exists: .aai/workflow/WORKFLOW.md
- Requirements, specs, decisions, and knowledge are separated by purpose.
- No acceptance criterion is satisfied without executable evidence.
- PASS without evidence is forbidden.

## Semantic roles (six phases — canon: .aai/roles/ROLES.md)
- Planning: scope, mapping, measurability, verification definition, strategy + worktree recommendation
- Implementation Preparation: the worktree gate — human decides worktree vs inline when isolation is recommended or required
- Implementation: code, tests, scripts (only after spec is frozen)
- Validation: execute verification, collect evidence, issue PASS/FAIL
- Code Review: spec compliance first, then code quality; gates merge/PR readiness
- Remediation: minimal fixes from a Validation or Code Review FAIL → re-validate

Role names may differ in a project, but semantics must not.

## Lifecycle
0) Bootstrap (one-time or rare): normalize roles/docs/workflow/templates; generate docs/TECHNOLOGY.md.
1) Intake: route new work via /aai-intake (or an INTAKE_*.prompt.md).
2) Loop: the six phases above, with gates (see .aai/workflow/WORKFLOW.md), until Validation PASS and Code Review PASS with evidence.
3) PR: /aai-pr stages only in-scope paths, commits, pushes, and opens the PR. A delegated role brief carries the product-doc obligation (the `user_visible`/`product_doc` decision, checked by `product-doc-check.mjs`). The agent never merges.
4) Merge: the operator reviews and merges.
5) Closeout: docs-audit close gate before any done-flip, then telemetry flush to METRICS.jsonl.

docs/ai/STATE.yaml is written only through .aai/scripts/state.mjs (the transactional CLI). Never hand-edit it.

## Knowledge hygiene
- docs/knowledge/FACTS.md is factual memory (no narrative).
- docs/knowledge/UI_MAP.md is UI-to-code trace map.
- docs/project-sessions/ is narrative project memory for human-readable session continuity.
- docs/project-sessions/ does not replace specs, decisions, or evidence.
- docs/archive/analysis/ is immutable history; do not extend archived analyses.

## Live dashboard process ownership

Use the terminal or background task that started the panel when available.
Otherwise, find the process listening on the requested loopback port and
verify the current user, launch script and checkout before acting.

- On macOS or Linux, start with `lsof -nP -iTCP:<port> -sTCP:LISTEN` and
  `ps -p <pid> -o pid=,user=,command=`. Resolve a legacy relative script
  against the process cwd from `lsof -a -p <pid> -d cwd -Fn` or
  `/proc/<pid>/cwd` on Linux. Match `.aai/scripts/aai-live-serve.mjs` in the
  intended checkout. Recheck the listener immediately before `kill -TERM <pid>`.
- On Windows, use `Get-NetTCPConnection -LocalPort <port> -State Listen` and
  `Get-CimInstance Win32_Process -Filter "ProcessId=<pid>"`. Check the owner
  with `Invoke-CimMethod -InputObject <process> -MethodName GetOwner` and
  match the absolute script argument. For a legacy relative script, use the
  original terminal task to confirm its checkout. Recheck the listener, then
  run `node <absolute-script-path> --stop <pid>` with the script of that
  checkout. It asks the server to end its agents and itself, and waits up to
  30 seconds for an answer and then up to 15 seconds for the exit. Exit 0
  means the server is gone. On any other exit code, for example with a server
  of an older version, recheck the listener and use `Stop-Process -Id <pid>`
  if it is still there. Then say that agents it started may still run.

`status` reports a verified URL, PID and checkout, or that the port is free.
For `start`, use `node <absolute-script-path> --port <port>` in that checkout
with the host terminal or background task and retain the handle. A stop
interrupts the exact original task or signals the verified process; on Windows
it sends the request above first, also when you hold the task, with the pid
of the listener and not of a shell around it. A free port counts as
stopped. On restart, verify release before starting the
on-disk script on the same port. Check its printed URL and HTTP response.
When ownership is unclear, surface the conflict and leave the listener alone.

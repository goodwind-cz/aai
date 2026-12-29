security_relevant: true

# Code review: live-windows-stop-ends-agents (diff HEAD ca24ef64, uncommitted)

Scope: `git diff HEAD` of the ride worktree Spec: docs/specs/SPEC-DRAFT-spec-live-windows-stop-ends-agents.md. No coaching in the dispatch. Worktree untouched; experiments in a scratch copy, removed. Owner's servers on 7331/7332 not touched.

## Verdicts
- spec_compliance: pass
- code_quality: FAIL (1 BLOCKING, 6 NON-BLOCKING)
- cannot_verify: see end

## spec_compliance (AC walk)
- Spec-AC-01 compliant: aai-live-serve.mjs requestStop / takeStopRequest + interval call the existing stop(); `live-stop TEST-001` passes here (8.1 s). Mutation `takeStopRequest() -> process.exit(0)` makes it fail (agents survive), so it bites.
- Spec-AC-02 compliant: TEST-002 passes (30.6 s); bounds 30 s + 15 s; file removed in finally; no process ended by the script.
- Spec-AC-03 compliant in code (no route added, no guard changed); startup discard of stale request at the `takeStopRequest(); // one left` line. TEST-003 passes; removing that line makes it fail. The test NAME overclaims, see B1.
- Spec-AC-04 compliant: PLAYBOOK.md keeps user/script/checkout checks, then listener recheck, then `--stop`, then Stop-Process only after non-zero exit; macOS/Linux SIGTERM text unchanged.
- confirmed-scope: every path maps. Script, PLAYBOOK -> Will do 1; tests + shell wrappers -> its tests; product doc + CHANGELOG -> user_visible docs; INDEX/EVENTS/decisions/test-runs -> ledgers. No remote shutdown, no button, no route, no guard change. No unmapped path.
- TEST-xxx exist and pass (4/4 under `node --test --test-name-pattern '^live-stop'`: 4 pass). tdd logs exist under docs/ai/tdd/spec-live-windows-stop-ends-agents/. Wrapper ids 9860-9863 unique; the skip pattern in the shell suite was extended to `live-stop`, so the node run does not double them.

## code_quality

### BLOCKING
B1. tests/skills/live-project-control.test.mjs (live-stop TEST-003 title, "no HTTP request stops the server ...") and tests/skills/test-aai-live-serve.sh:1141 ("no HTTP request and no old request stops the server"). Review rule: a test name claiming a universal negative while asserting a subset is BLOCKING. It probes 4 routes x GET/POST. Scenario: someone adds any other route that calls stop(). Repro: adding `if (url === '/project/halt') { res.writeHead(200); res.end('x'); void stop(); return; }` before the `/project-panel.css` route leaves TEST-003 GREEN (run: pass 1, fail 0). Diff of the mutation: the review scratch folder: repro-halt-route.diff
  backed-by: repro the review scratch folder: repro-halt-route.diff
  Smallest fix: rename the test and wrapper to what it proves ("the likely stop routes do not stop the server, and a request left for an earlier pid is discarded"); same for TEST-001's "and nothing else" (it asserts one bystander and one second server). Do not change the frozen spec AC text.

### NON-BLOCKING (recommended disposition)
N1. TEST-002 bound (`Date.now()-began < 45_000`) starts before the requester process spawns and loads the whole server module graph (node:sqlite etc.); the requester spends 30 s + load time. On a loaded native Windows runner a load over ~14 s fails it. Scenario: slow runner. Fix: measure inside the requester or allow 60 s (test timeout is 90 s). Remediate in tree.
N2. aai-live-serve.mjs requestStop: the unconditional `fs.rmSync(file)` before the write and in `finally` lets two concurrent requesters for one pid delete each other's file; the loser waits 30 s and exits 1. Rare, falls back to force. Document or ignore; promote to follow-up only if seen.
N3. Message honesty: when the process dies without taking the file, the output says "did not take the stop request; agents it started may still run", though the process is gone. A held-task pid that is the shell, not node, also waits the full 30 s. The playbook line "also to a task you hold" does not say the pid must be the node server's. Fix: state that the pid is the verified listener's, and say "is gone" if !processAlive after the wait. Remediate in tree.
N4. Wording drift: product doc and CHANGELOG say "does not exit within 45 seconds"; the code allows 30 s to take plus 15 s to exit (45 total, 15 for the exit). Align text.
N5. processAlive uses process.kill(pid,0): a zombie on macOS/Linux whose parent does not reap still counts as alive, so --stop can report "took the request but did not exit". Windows (libuv checks exit code) is the target; harmless there. Mention in residual risks; no code change.
N6. Trust argument holds for the stated model (file in the checkout, not HTTP, same write privilege as editing the script; symlink at the path is only unlinked; stale file removed synchronously at start before listen; two servers have different pids). It does not hold where docs/ai/live is writable by a user who cannot write .aai/scripts (group-writable docs, shared share). The spec's residual risks list the network share; add this case. Effect is only a denial of service of the dashboard.

## What I pressed and found sound
- Existing stop() is idempotent (`stopping` flag), interval is unref'd and cannot refire after the take; macOS/Linux signal path unchanged; no HTTP guard or route changed.
- unlink while the requester holds no handle (writeFileSync closed); a delete-pending/AV-held file makes unlink fail and the poll retries every 500 ms.
- Top-level `await main()`: no importer of the module besides spawning it; `--stop` exits before any server side effect (cache sweep, listen).
- Invalid or huge pid -> exit 2 / "no process"; ledger and gitignore: docs/ai/live/** is ignored, so the request file cannot be committed.
- Mutations (halt route, drop startup discard, process.exit(0) instead of stop()) were applied in the scratch copy; only the halt route survived.

## cannot_verify
- Native Windows behavior (delete-pending, process.kill(pid,0), stubborn-agent stub and taskkill tree end in TEST-001): needs the CI job "Project control dashboard under native Windows".
- Get-NetTCPConnection / GetOwner / Stop-Process steps of the playbook: run by an agent, tested only for order.
- Runtime on a slow runner for TEST-002 (N1) and the 1.5 s window of TEST-003.
- Full sweep on this tree (running elsewhere; not started here).
- File permissions on a real Windows checkout (mode 0o700/0o600 are ignored there).

state_update_commands: none (read-only reviewer).

## Dispositions
- B1, N1, N3, N4: fixed in the tree (test and wrapper titles, 60 s bound, message and playbook wording, exact times).
- N2, N5, N6: filed as fu-live-stop-request-edge-cases. The code comment no longer claims more than N6 allows.

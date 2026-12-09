#!/usr/bin/env bash
# Review repro (round 3, live-claude-ship-denied-shell): two AAI Live servers serve the same repository
# (no per-checkout lock; every server discovers every linked worktree). A ship run is started from
# server A. POST /project/cancel sent to server B returns 202 and marks the row cancelled, but B holds
# no controller for A's agent, so the agent never receives SIGTERM and keeps running. Server B then
# accepts assign + start of the same ref, so a second agent runs in the same worktree beside the first.
# Usage: bash <this file> <path to a checkout at the reviewed HEAD>. Exit 1 = defect reproduced.
set -euo pipefail
SRC="${1:?checkout path}"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/cr3-repro.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
git -C "$SRC" archive HEAD .aai tests/skills | tar -x -C "$WORK"
cd "$WORK"
cat >> tests/skills/live-project-control.test.mjs <<'PROBE'

test('REVIEW-PROBE-R3: cancel through a second Live server leaves the agent running', { timeout: 90_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  const ref = 'late-pr';
  await intake(f.checkout, ref);
  const a = await server(f, bin, { restrictPath: true });
  const b = await server(f, bin, { restrictPath: true });
  const primary = (await a.get()).tasks.find(task => task.ref === ref).worktree;
  assert.equal((await a.post('/project/assign', { worktree: primary, ref, agent: 'claude' })).status, 202);
  assert.equal((await a.post('/project/start', { worktree: primary, ref, mode: 'ship' })).status, 202);
  const tree = treeId(await waitFor(a.get, data => taskIn(data, ref)?.run?.session, 'live run has a session'), ref);
  const wt = dedicated(f.checkout, ref);
  const pid = Number(await waitFor(() => readFile(join(wt, 'stub.pid'), 'utf8').catch(() => ''), value => value, 'stub pid'));
  const viaB = await b.post('/project/cancel', { worktree: tree, ref, reason: 'cancel' });
  const row = taskIn(await b.get(), ref).run.state;
  await delay(6_000);
  const alive = !gone(pid);
  const assign = (await b.post('/project/assign', { worktree: tree, ref, agent: 'claude' })).status;
  const start = (await b.post('/project/start', { worktree: tree, ref, mode: 'ship' })).status;
  await delay(1_500);
  const turns = (await turnLog(wt)).length;
  console.log(`R3 cancel-via-B=${viaB.status} row=${row} first-agent-alive-6s-later=${alive} reassign=${assign} restart=${start} agent-turns-in-worktree=${turns} first-agent-still-alive=${!gone(pid)}`);
  try { process.kill(pid, 'SIGKILL'); } catch {}
  assert.ok(!(viaB.status === 202 && alive), 'cancel answered 202 and marked the row cancelled while the run agent kept running');
});
PROBE
set +e
env -u AAI_ROLE node --test --test-name-pattern 'REVIEW-PROBE-R3' tests/skills/live-project-control.test.mjs >probe.log 2>&1; probe=$?
set -e
grep -o 'R3 cancel-via-B=.*' probe.log | head -1 || true
[ "$probe" -ne 0 ] && exit 1
exit 0

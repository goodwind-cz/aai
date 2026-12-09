#!/usr/bin/env bash
# Review repro (round 2, live-claude-ship-denied-shell): TEST-6463 claims "an aborted job late write
# cannot land on a re-assigned and restarted run", but it only asserts the runs row. Mutant M1 drops
# the run_id guard from recordProgress; TEST-6463 still passes while a probe shows the aborted job's
# late result landing as a progress row of the restarted run.
# Usage: bash <this file> <path to a checkout at the reviewed HEAD>. Exit 1 = TEST-6463 survives M1.
set -euo pipefail
SRC="${1:?checkout path}"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/cr-repro.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
git -C "$SRC" archive HEAD .aai tests/skills | tar -x -C "$WORK"
cd "$WORK"
cat >> tests/skills/live-project-control.test.mjs <<'PROBE'

test('REVIEW-PROBE: an aborted job late result adds no progress row to the restarted run', { timeout: 60_000 }, async t => {
  const f = await fixture(t);
  const bin = join(f.root, 'agent bin');
  await installClaude(bin);
  const ref = 'late-restart';
  await intake(f.checkout, ref);
  const { get, post } = await server(f, bin, { restrictPath: true });
  const primary = (await get()).tasks.find(task => task.ref === ref).worktree;
  assert.equal((await post('/project/assign', { worktree: primary, ref, agent: 'claude' })).status, 202);
  assert.equal((await post('/project/start', { worktree: primary, ref, mode: 'ship' })).status, 202);
  const tree = treeId(await waitFor(get, data => taskIn(data, ref)?.run?.session, 'live run has a session'), ref);
  const wt = dedicated(f.checkout, ref);
  assert.equal((await post('/project/cancel', { worktree: tree, ref, reason: 'cancel' })).status, 202);
  assert.equal((await post('/project/assign', { worktree: tree, ref, agent: 'claude' })).status, 202);
  assert.equal((await post('/project/start', { worktree: tree, ref, mode: 'ship' })).status, 202);
  await waitFor(() => readFile(join(wt, 'second.pid'), 'utf8').catch(() => ''), value => value, 'second run started');
  await delay(4_000);
  const rows = (await get(`/project/progress/${tree}/${ref}`)).rows;
  assert.ok(!rows.some(row => row.text.includes('pull/77')), `late result landed as progress: ${JSON.stringify(rows)}`);
  await post('/project/cancel', { worktree: tree, ref, reason: 'cancel' });
});
PROBE
node -e '
const fs=require("fs");const f=".aai/scripts/lib/live-project-runs.mjs";let s=fs.readFileSync(f,"utf8");
const a="WHERE ref = ? AND owner = ? AND run_id = ?)`)\n          .run(ref, new Date().toISOString(), kind, clipped, ref, process.pid, runId);";
if(!s.includes(a)){console.error("anchor missing");process.exit(2)}
fs.writeFileSync(f,s.split(a).join("WHERE ref = ? AND owner = ?)`)\n          .run(ref, new Date().toISOString(), kind, clipped, ref, process.pid);"));'
set +e
env -u AAI_ROLE node --test --test-name-pattern 'REVIEW-PROBE' tests/skills/live-project-control.test.mjs >probe.log 2>&1; probe=$?
env -u AAI_ROLE node --test --test-name-pattern 'TEST-6463' tests/skills/live-project-control.test.mjs >t6463.log 2>&1; t6463=$?
set -e
echo "M1 applied: REVIEW-PROBE rc=$probe (nonzero = late result landed), TEST-6463 rc=$t6463 (0 = mutant survives)"
grep -o 'late result landed as progress: .*' probe.log | head -1 || true
if [ "$probe" -ne 0 ] && [ "$t6463" -eq 0 ]; then exit 1; fi
exit 0

# Code review: live-run-progress-log-ui

Reviewer model: claude-opus-5-6 (fresh context; the implementer was the same model family).

```yaml
review:
  scope: 83593dbb...576ac5ee
  spec: docs/specs/SPEC-DRAFT-spec-live-run-progress-log-ui.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "live-project-panel.js:1148-1159; TEST-001 rerun green" }
      - { ac: Spec-AC-02, call: non-compliant, citation: "live-project-panel.js:1213 (B1, no last read) and :1207 (B2, two reads); REPRO-A, REPRO-B" }
      - { ac: Spec-AC-03, call: compliant, citation: "live-project-panel.js:1163-1189; TEST-003 rerun green; browser-chromium.log" }
      - { ac: Spec-AC-04, call: non-compliant, citation: "live-project-panel.js:1213 (B1, an ended run keeps the text of a working one); REPRO-A" }
      - { ac: Spec-AC-05, call: compliant, citation: "live-project-panel.js:1229-1243; live-control.css:502-515; TEST-005 rerun green; browser-chromium.log and shots" }
      - { ac: Spec-AC-06, call: compliant, citation: "live-project-panel.js:1241-1242; TEST-006 rerun green" }
      - { ac: confirmed-scope, call: compliant, citation: "every changed path maps, see below" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, file: .aai/scripts/lib/live-project-panel.js, line: 1213,
          issue: "settled is never cleared while the run works, and a stopped run can have the same JSON as the stop before it",
          failure_scenario: "detail open; from another window the run is paused, resumed and paused again: the page says 'The agent is working' for good and makes no last read" }
      - { rank: BLOCKING, file: tests/skills/live-project-control.test.mjs, line: 2510,
          issue: "TEST-002 claims 'one read at a time' but does not cover choosing the part again; reading is kept per view (live-project-panel.js:1207), so the claim is false",
          failure_scenario: "a read is slow; the reader chooses Intake and then Agent steps: a second read starts beside the first" }
  cannot_verify:
    - { claim: "a screen reader announces state changes once and no steps", closes_with: "a check with a real screen reader (disclosed in the spec)" }
    - { claim: "scroll anchoring, selection and focus work in Safari and Firefox", closes_with: "the browser check in those engines; only Chromium was run" }
    - { claim: "contrast of the kind badge, including Denied", closes_with: "a measurement of .control-state; the browser log covers time, text and note only" }
    - { claim: "no regression in the other suites and on Windows", closes_with: "the full sweep and CI on the final commit" }
  overall: fail
```

security_relevant: false

## Scope

`git diff 83593dbb...HEAD`, 10 files. The only uncommitted path is the append-only ledger `docs/ai/EVENTS.jsonl`.
Confirmed scope: the panel, its styles and the tests map to Will do 1 and 2; the changelog, product doc, spec, index and ledgers support them. No route or storage file changed, as announced.

I reran TEST-001 to TEST-007: all pass. The mutation records name the sha256 of the current panel file. I read the browser log and two of the six screenshots; I did not rerun the browser check.

## Findings

### B1 BLOCKING: the page can say "The agent is working" for good after the run stopped

`live-project-panel.js:1213`. `readSteps` returns early when the run is not working and `view.settled` equals the JSON of the run. `settled` is not cleared when the run works again. The server writes `run_id`, `owner` and `error` as null on a pause, so two pauses of one session give the same JSON. Against a real server with a stub agent:

- after the first pause: "The agent is not running · Paused", 1 step
- after the resume: "The agent is working. New steps appear by themselves.", 2 steps
- after the second pause: still "The agent is working. New steps appear by themselves."; run JSON equal: true

The last read is skipped too, so the final steps can be missing. It breaks Spec-AC-02, Spec-AC-04 and D4. A run that fails twice with the same error takes the same path by reading the code; I did not run that case. The dialog is modal, so the resume has to come from another window or device. Closing and opening the detail repairs the page.

Recommended: remediate in tree. Clear `view.settled` when the run works, and add a test of stop, resume, same stop.

backed-by: REPRO-A below, exit 1.

### B2 BLOCKING: two reads can run at once, and TEST-002 claims they cannot

`live-project-panel.js:1207`. The `reading` flag belongs to the view. Choosing another part and then Agent steps builds a new view with a new flag while the old read is still open. Spec-AC-02 says never two reads at a time. The harm is small: one more GET, and the late answer reaches only the detached view. It blocks because it breaks the literal criterion and because the review rules make a test name with a false universal claim blocking.

Recommended: remediate in tree. Keep one flag for all views and read the new view as soon as the old read ends, so it does not wait for the next tick. Extend TEST-002 with this sequence.

backed-by: REPRO-B below, exit 1.

### Notes

- INFO: `browser.mjs` in the evidence folder names a path of another local project. The folder is gitignored; do not force-add that file.
- There are no NON-BLOCKING findings, so no dispositions are open.

## Repro

Appended to a scratch copy of `tests/skills/live-project-control.test.mjs`, with one more branch in its Claude stand-in: for `again-ship` it emits one tool call and stays alive.
Run: `node --test --test-name-pattern '^REPRO' tests/skills/live-project-control.test.mjs`, exit 1, both fail.

```js
test('REPRO-A: a run paused, resumed and paused again', { timeout: 90000 }, async t => {
  const f = await fixture(t); const bin = join(f.root, 'agent bin'); await installClaude(bin);
  const ref = 'again-ship'; await intake(f.checkout, ref);
  const { get, post } = await server(f, bin, { restrictPath: true });
  const primary = (await get()).tasks.find(task => task.ref === ref).worktree;
  await post('/project/assign', { worktree: primary, ref, agent: 'claude' });
  await post('/project/start', { worktree: primary, ref, mode: 'ship' });
  const project = await prepared(get, ref); const wt = taskIn(project, ref).worktree;
  const page = await stepsPage({ read: get, project }); await page.show(taskIn(project, ref));
  const runs = [];
  const until = async state => { await waitFor(async () => { page.context.project = await get(); await page.tick(); await delay(300); await page.tick(); return taskIn(page.context.project, ref).run; }, r => r.state === state && r.session, state); await delay(400); await page.tick(); };
  await until('starting').catch(async e => { console.log(e.message.slice(0, 600)); throw e; });
  assert.equal((await post('/project/pause', { worktree: wt, ref })).status, 202); await until('paused');
  runs.push(taskIn(page.context.project, ref).run); console.log('after 1st pause:', page.status().textContent, page.items().length);
  assert.equal((await post('/project/resume', { worktree: wt, ref })).status, 202); await until('starting');
  console.log('resumed:', page.status().textContent, page.items().length);
  assert.equal((await post('/project/pause', { worktree: wt, ref })).status, 202);
  const reads = page.calls.length; await until('paused'); for (let i = 0; i < 5; i++) await page.tick();
  runs.push(taskIn(page.context.project, ref).run);
  console.log('after 2nd pause:', page.status().textContent, '| extra reads', page.calls.length - reads, '| run JSON equal', JSON.stringify(runs[0]) === JSON.stringify(runs[1]), JSON.stringify(runs[1]));
  assert.match(page.status().textContent, /not running/);
});
test('REPRO-B: the part is chosen again while a read is slow', async () => {
  let open = 0, peak = 0; const page = await stepsPage({ read: () => { peak = Math.max(peak, ++open); return new Promise(() => {}); } });
  await page.show(); await page.tab('Intake'); await page.tab('Agent steps');
  assert.equal(peak, 1, 'two reads at a time');
});
```

## Next steps

Fix B1 and B2 with a failing test first, rerun TEST-001 to TEST-007 and the mutation records, then review again.

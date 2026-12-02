// Test-only Node preload. The public diagnostic supplies a fresh fixture root.
import { createHash } from 'node:crypto';
import fs from 'node:fs';
import { syncBuiltinESMExports } from 'node:module';
import { resolve } from 'node:path';
import { DecisionBroker } from './csv-broker.mjs';

const checkpoint = process.env.AAI_INTAKE_CRASH_CHECKPOINT;
const worktree = process.env.AAI_INTAKE_CRASH_FIXTURE;
if (process.argv[2] === 'run' && typeof process.send === 'function' &&
    ['accepted', 'published'].includes(checkpoint) && worktree === fs.realpathSync(process.cwd())) {
  const hit = resolve(worktree, 'crash.json');
  const trace = resolve(worktree, 'publications.jsonl');
  let accepted;

  function crash(publication) {
    try {
      fs.writeFileSync(hit, JSON.stringify({ ...accepted, checkpoint, pid: process.pid, publication }), {
        flag: 'wx', mode: 0o600
      });
    } catch (error) {
      if (error.code === 'EEXIST') return;
      throw error;
    }
    process.kill(process.pid, 'SIGKILL');
  }

  for (const method of ['linkSync', 'renameSync']) {
    const publish = fs[method];
    fs[method] = function (from, to) {
      const result = publish.call(this, from, to);
      if (accepted && to === resolve(worktree, accepted.spec)) {
        const hash = createHash('sha256').update(fs.readFileSync(to)).digest('hex');
        fs.appendFileSync(trace, `${JSON.stringify({ pid: process.pid, hash })}\n`, { mode: 0o600 });
        if (checkpoint === 'published') crash(hash);
      }
      return result;
    };
  }
  syncBuiltinESMExports();

  const apply = DecisionBroker.prototype.apply;
  DecisionBroker.prototype.apply = function (...args) {
    const { session, question, ref, spec, choice, via, effects } = this.status();
    if (choice && ['chat', 'panel'].includes(via)) {
      accepted = { session, question, ref, spec, choice, via, effects };
      if (effects === 0 && checkpoint === 'accepted') crash(null);
    }
    return apply.apply(this, args);
  };
}

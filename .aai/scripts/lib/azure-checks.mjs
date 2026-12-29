// azure-checks.mjs — the CI checks of an Azure DevOps pull request, in the check shape watch-ci.mjs settles.
//
// Sources (spec-azure-watch-ci D1): build validation and status check policy evaluations, plus pull request
// statuses. Reviewer, comment and work item policies are people, not CI, and are never returned.
// A verdict counts only with proof that it belongs to the head of the source branch: a build through the
// parents of the merge commit it built, a status through its pull request iteration.
// Bucket `unverified` carries a `reason`: settled, but nobody can say what it means for the current head.
// Every unreadable or malformed answer throws; the caller reports "could not tell".
const TYPE_BUILD = '0609b952-1397-4640-95ec-e00a01b2c241';
const TYPE_STATUS = 'cbdc66da-9728-4af8-aada-9a5a32e4a226';
const PAGE = 100;
const PAGES = 100;
const EVALUATION_STATUSES = ['queued', 'running', 'approved', 'rejected', 'notApplicable', 'broken'];
const STATE_BUCKET = { succeeded: 'pass', failed: 'fail', error: 'fail', pending: 'pending', notSet: 'pending', notApplicable: 'skipping' };

const sha = (s) => /^(?:[a-f0-9]{40}|[a-f0-9]{64})$/i.test(s || '');
const fail = (message) => { throw Error(`azure-checks: ${message}`); };
// A value outside the documented set is never passed on: it could spell a bucket.
const unknownState = (name, value) => fail(`${name}: unknown state "${value}"`);
const stateBucket = ({ name, state }) => (Object.hasOwn(STATE_BUCKET, state) ? STATE_BUCKET[state] : unknownState(name, state));
const newest = (list) => list.reduce((a, b) => (a && a.id > b.id ? a : b), null);

function parse(result, what) {
  if (result.error || result.status !== 0) {
    const why = result.error?.message || String(result.stderr || '').trim().split('\n')[0] || `exit ${result.status}`;
    fail(`could not read ${what}: ${why}`);
  }
  try { return JSON.parse(result.stdout); } catch { return fail(`${what}: the answer is not JSON`); }
}

function list(result, what, valid) {
  const { value } = parse(result, what) ?? {};
  if (!Array.isArray(value) || !value.every((v) => v && valid(v))) fail(`malformed ${what}`);
  return value;
}

// `release` is the Azure release adapter of platform-adapter.mjs; `pr` a number, or undefined with `branch`
// for the one open pull request of that branch. The returned function reads the checks once.
export function azureChecksReader({ release, pr, branch, required = false }) {
  parse(release.repoView(), 'the repository');
  let number = pr;
  if (number === undefined) {
    const open = parse(release.prList({ head: branch, state: 'open' }), 'the pull requests').filter((p) => !p.isCrossRepository);
    if (open.length !== 1) fail(`branch ${branch} has ${open.length} open pull requests; name one with --pr`);
    number = open[0].number;
  }
  const parents = new Map(); // merge commit -> its parents, which never change

  const branchHead = (name) => {
    const ref = list(release.readRefs(name), 'the source branch', (r) => typeof r.name === 'string').find((r) => r.name === `refs/heads/${name}`);
    return sha(ref?.objectId) ? ref.objectId : fail(`source branch ${name} not found`);
  };
  const policies = () => {
    const all = new Map();
    for (let page = 0; page < PAGES; page += 1) {
      const records = parse(release.readPolicies({ n: number, top: PAGE, skip: all.size }), 'the policies');
      if (!Array.isArray(records)) fail('malformed policies');
      if (!records.length) return [...all.values()];
      for (const r of records) {
        const c = r?.configuration;
        if (!r?.evaluationId || typeof r.status !== 'string' || typeof c?.type?.id !== 'string' || typeof c.isBlocking !== 'boolean') fail('malformed policy evaluation');
        if (all.has(r.evaluationId)) fail('policy evaluations repeated during pagination');
        all.set(r.evaluationId, r);
      }
    }
    return fail('too many policy evaluations');
  };
  // A pull request build checks out the merge of the source and target branches, so the head is a parent of it.
  const builtFrom = (build, head) => {
    const commit = build.sourceVersion;
    if (!sha(commit)) fail(`malformed build ${build.id}: no source version`);
    if (commit === head) return true;
    if (!parents.has(commit)) {
      const read = parse(release.readCommit(commit), 'the commit a build used')?.parents;
      if (!Array.isArray(read)) fail(`malformed commit ${commit}`);
      parents.set(commit, read);
    }
    return parents.get(commit).includes(head);
  };

  // An evaluation status that decides without a build or status behind it, or null.
  const byItself = (name, status) => {
    if (status === 'notApplicable') return { name, bucket: 'skipping' };
    if (status === 'broken') return { name, bucket: 'unverified', reason: 'Azure reports an error in the policy itself' };
    return EVALUATION_STATUSES.includes(status) ? null : unknownState(name, status);
  };

  const buildCheck = ({ status, configuration: { settings, isBlocking } }, head, isDraft) => {
    const definition = settings?.buildDefinitionId;
    if (!Number.isSafeInteger(definition)) fail('malformed policy: a build validation names no pipeline');
    const build = newest(list(release.readBuilds({ n: number, definition }), 'the builds',
      (b) => Number.isSafeInteger(b.id) && typeof b.status === 'string'));
    const name = settings.displayName || build?.definition?.name || `pipeline ${definition}`;
    const settled = byItself(name, status);
    if (settled) return settled;
    // Azure starts no build here, so waiting would last until the deadline.
    const byHand = settings.manualQueueOnly === true ? 'its build is started by hand' : isDraft && 'a draft pull request starts no build';
    // A build that still runs is waited for. When no other follows, only if it may be of this push.
    if (build && build.status !== 'completed' && !(byHand && sha(build.sourceVersion))) return { name, bucket: 'pending' };
    const current = Boolean(build) && builtFrom(build, head);
    if (current && status === 'approved' && ['succeeded', 'partiallySucceeded'].includes(build.result)) return { name, bucket: 'pass' };
    if (current && status === 'rejected' && ['failed', 'canceled', 'partiallySucceeded'].includes(build.result)) return { name, bucket: 'fail' };
    if (!current && byHand) return isBlocking ? { name, bucket: 'unverified', reason: `${byHand} and none ran for this push` } : { name, bucket: 'skipping' };
    return { name, bucket: 'pending' };
  };

  // The newest status of each context. One of another push is left out before the newest is chosen: the CI of
  // an earlier push may report last. `proven` is false when nothing says which push a status is about.
  const latestStatuses = (iterations, head) => {
    const heads = new Map(iterations.map((i) => [i.id, i.sourceRefCommit.commitId]));
    const onePush = [...heads.values()].every((h) => h === head);
    const latest = new Map();
    for (const s of list(release.readPrResource(number, 'statuses'), 'the statuses',
      (v) => Number.isSafeInteger(v.id) && typeof v.state === 'string' && typeof v.context?.name === 'string')) {
      if (s.iterationId && heads.get(s.iterationId) !== head) continue;
      const name = s.context.genre ? `${s.context.genre}/${s.context.name}` : s.context.name;
      const key = name.toLowerCase();
      if (latest.get(key)?.id > s.id) continue;
      latest.set(key, { id: s.id, name, state: s.state, proven: Boolean(s.iterationId) || onePush });
    }
    return latest;
  };
  const unknownPush = (name) => ({ name, bucket: 'unverified', reason: 'posted without an iteration, so it may belong to an older push' });

  const statusCheck = ({ status, configuration: { settings } }, latest) => {
    if (typeof settings?.statusName !== 'string') fail('malformed policy: a status check names no status');
    const name = settings.statusGenre ? `${settings.statusGenre}/${settings.statusName}` : settings.statusName;
    const posted = latest.get(name.toLowerCase());
    if (posted) posted.covered = true; // reported here, not once more as a status of its own
    const settled = byItself(name, status);
    if (settled) return settled;
    const bucket = posted ? stateBucket(posted) : 'pending';
    if (bucket === 'pending') return { name, bucket };
    if (!posted.proven) return unknownPush(name);
    // The policy decides whether a success counts (it may accept one identity only). While the two disagree,
    // Azure has not caught up. Only the policy itself can say that it does not apply (byItself).
    const agree = bucket === (status === 'approved' ? 'pass' : 'fail');
    return { name, bucket: agree ? bucket : 'pending' };
  };

  return () => {
    const pull = parse(release.prView({ n: number }), 'the pull request');
    if (pull.isCrossRepository) fail('a pull request from a fork is not supported');
    const head = branchHead(pull.headRefName);
    const iterations = list(release.readPrResource(number, 'iterations'), 'the iterations',
      (i) => Number.isSafeInteger(i.id) && sha(i.sourceRefCommit?.commitId));
    if (newest(iterations)?.sourceRefCommit.commitId !== head) {
      return { head, checks: [{ name: 'the latest push, which Azure has not registered yet', bucket: 'pending' }] };
    }
    const latest = latestStatuses(iterations, head);
    const checks = [];
    for (const record of policies()) {
      const { type, settings, isBlocking, isEnabled, isDeleted } = record.configuration;
      if (isEnabled === false || isDeleted === true) continue;
      const isBuild = type.id.toLowerCase() === TYPE_BUILD;
      // The Status type id is not in Microsoft's reference, so its setting names identify it as well.
      if (!isBuild && type.id.toLowerCase() !== TYPE_STATUS && settings?.statusName === undefined) continue;
      const wanted = isBlocking || !required;
      if (wanted) checks.push(isBuild ? buildCheck(record, head, pull.isDraft) : statusCheck(record, latest));
    }
    if (!required) {
      for (const s of latest.values()) {
        if (s.covered) continue;
        const bucket = stateBucket(s);
        checks.push(s.proven || bucket === 'pending' ? { name: s.name, bucket } : unknownPush(s.name));
      }
    }
    if (branchHead(pull.headRefName) !== head) fail('PR head changed during observation');
    return { head, checks };
  };
}

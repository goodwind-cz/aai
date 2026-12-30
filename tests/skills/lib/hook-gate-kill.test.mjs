// hook-gate-kill.test.mjs - node:test cases for the kill-by-name gate of .aai/scripts/hook-gate.mjs
// (spec-kill-by-name-guard, TEST-8911 to TEST-8914). The gate judges a text: no case runs pkill or killall.
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { decide } from '../../../.aai/scripts/hook-gate.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');
const LAUNCHER = path.join(ROOT, '.aai/scripts/claude-hook-gate.sh');
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'aai-hkill-'));
after(() => fs.rmSync(TMP, { recursive: true, force: true }));

const CEILING = 262144;
const payload = (command) => JSON.stringify({ hook_event_name: 'PreToolUse', tool_name: 'Bash', tool_input: { command } });
const judge = (command) => decide('kill-by-name', { payload: payload(command), env: {}, root: '.' }, {});
let seq = 0;
const launch = (text, { launcher = LAUNCHER, env = {} } = {}) => {
  const file = path.join(TMP, `p${seq += 1}.json`);
  fs.writeFileSync(file, text);
  const fd = fs.openSync(file, 'r');
  try {
    return spawnSync('bash', [launcher, 'kill-by-name'], { stdio: [fd, 'pipe', 'pipe'], encoding: 'utf8', env: { ...process.env, CLAUDE_PROJECT_DIR: TMP, ...env } });
  } finally { fs.closeSync(fd); }
};

const BLOCKED = [
  'pkill -f "test-aai-x.sh" -u 501', 'killall node', 'pkill', 'pkill --help',
  // after a separator, on a later line, in a group or a control structure
  'cd /tmp; pkill x', 'true && pkill x', 'false || killall x', 'ps | pkill x', 'sleep 1 & pkill x', 'ls\npkill x', 'ls \\\n  && pkill x',
  '(pkill x)', '{ pkill x; }', '! pkill x', 'if pkill x; then :; fi', 'for i in 1 2; do pkill $i; done', 'while true; do killall x; done',
  'f() { pkill x; }', 'case $a in b) pkill x ;; esac',
  // substitutions, quoted or not
  'echo $(pkill x)', 'echo "done: $(pkill x)"', 'echo `pkill x`', 'diff <(pkill x) /dev/null', 'a=$(pkill x)', 'echo $(( $(pkill x) + 1 ))',
  // behind assignments, redirections and programs that run their arguments
  'A=1 B="2 3" pkill x', '2>/dev/null pkill x', 'echo a &>/dev/null; pkill x', 'echo a 2>&1 | pkill x',
  'sudo pkill x', 'sudo -n -u root pkill x', 'sudo -nu root A=1 pkill x', 'sudo --user root pkill x', 'sudo --group g pkill x', 'env --chdir /tmp --unset A pkill x', 'timeout --signal KILL --kill-after 5 10 pkill x',
  'nice --adjustment 5 pkill x', 'echo x | xargs --max-args 1 --max-procs 2 pkill', 'doas pkill x', 'env A=1 pkill x', 'env -i -u HOME pkill x',
  'command pkill x', 'command -p pkill x', 'builtin command pkill x', 'exec pkill x', 'nohup pkill x &', 'setsid pkill x', 'time -p pkill x',
  'nice -n 5 pkill x', 'timeout -k 5 -s KILL 10 pkill x', 'timeout 10 pkill x', 'stdbuf -oL pkill x', 'sudo nohup nice pkill x',
  'echo x | xargs pkill', 'echo x | xargs -n1 -I {} pkill {}', 'echo x | xargs -n 1 -- pkill -f',
  // by path or with quotes and backslashes the shell removes
  '/usr/bin/pkill x', '"/usr/bin/killall" x', '\\pkill x', '"pkill" x', "'killall' x",
  // a script text handed to a shell or eval
  'bash -c "pkill x"', "sh -c 'cd /tmp; pkill x'", "bash -lc 'pkill x'", "bash -o pipefail -c 'pkill x'", "/bin/zsh -c 'pkill x'",
  'bash -c "bash -c \'pkill x\'"', 'eval "pkill x"', 'eval pkill x', "sudo bash -c 'pkill x'", "xargs -I{} sh -c 'pkill {}'",
  // the text around a real call does not hide it
  "echo it\\'s; pkill x", "echo $'it\\'s'; pkill x", 'echo "a # b"; pkill x', "cat > f <<'EOF'\ntext\nEOF\npkill x", "cat <<-EOF\n\ttext\n\tEOF\nkillall x",
  // the shell runs the substitutions of a heredoc body whose mark is not quoted
  'cat <<EOF\n$(pkill x)\nEOF', 'cat <<EOF\nit\'s "`pkill x`"\nEOF', 'git commit -m "$(cat <<EOF\nmsg $(killall x)\nEOF\n)"', 'cat <<-EOF\n\ta $(\n\tpkill x)\n\tEOF',
  'cat <<A <<\'B\'\n$(pkill x)\nA\ntext\nB', 'cat \\\n <<EOF\n$(pkill x)\nEOF', 'function f { pkill x; }; f', 'function f() { pkill x; }', 'coproc pkill x',
  'echo $((1<<2))\npkill x', 'cat <<< EOF\npkill x', 'a=(b c); pkill x', 'echo ${a#b}; pkill x', 'echo a#b; pkill x',
];
const PASSES = [
  'kill 4711', 'kill -9 "$pid"', 'kill -- -4711', 'ls',
  // a mention
  'grep pkill file', 'grep -rn "pkill\\|killall" .', "echo 'pkill x; killall y'", 'echo "never use pkill"', 'echo "a; pkill x"', 'echo pkill', 'man pkill',
  'command -v pkill', 'which killall', 'type pkill', 'git commit -m "docs: pkill is blocked; killall too"', 'git log --grep pkill',
  "git commit -F - <<'EOF'\npkill x\nEOF", 'git commit -m "$(cat <<\'EOF\'\nfix: no more\npkill x\nEOF\n)"', "cat > notes.md <<'EOF'\npkill x\nkillall y\nEOF\nls",
  'cat > a <<A > b <<B\npkill x\nA\nkillall y\nB\n', 'cat <<\'EOF\'\n$(pkill x)\nEOF', 'cat <<"EOF"\n`pkill x`\nEOF', 'cat <<\\EOF\n$(pkill x)\nEOF',
  'cat <<EOF\npkill x; it\'s "pkill\n\\$(pkill x)\nEOF', 'cat <<EOF\n$(date) (pkill x)\nEOF\nls',
  '# pkill x', 'ls # then pkill x', 'ls\n# a comment, it\'s only: pkill x\nls', 'echo a > pkill', 'cat < killall',
  'names=(pkill killall)', 'for n in pkill killall; do echo $n; done', '[[ $c == pkill ]]', '[[ $c =~ (pkill|killall) ]]', 'case $c in\n  pkill) echo no ;;\n  killall) echo no ;;\nesac',
  'NAME=pkill', 'echo a \\\n  pkill', 'git status | grep -c pkill', 'bash -c "grep pkill f"', "bash script.sh -c 'pkill x'", 'sudo -l | grep pkill',
  // another program whose name only holds the word
  'pkill-report x', './my-pkill.sh', 'killall.sh', '/usr/bin/pkill.d/x', 'pgrep -f x',
];

test('TEST-8911 every listed form of pkill and killall is denied', () => {
  for (const c of BLOCKED) assert.equal(judge(c).code, 2, `must be blocked: ${JSON.stringify(c)}`);
});

test('TEST-8912 every listed mention, other command and kill by number passes', () => {
  for (const c of PASSES) assert.deepEqual(judge(c), { code: 0, stderr: '' }, `must pass: ${JSON.stringify(c)}`);
});

test('TEST-8913 the launcher denies with a reason that names the way out, and fails open', () => {
  const r = launch(payload('pkill -x nothing'));
  assert.equal(r.status, 2);
  assert.equal(r.stdout, '');
  assert.match(r.stderr, /^Blocked: pkill and killall /);
  assert.match(r.stderr, /only a process you started yourself, by its exact PID/);
  assert.match(r.stderr, /kill <pid>/);
  assert.match(r.stderr, /not even for your own processes/);
  assert.equal(launch(payload('killall x')).status, 2);
  assert.equal(launch(payload('grep pkill f')).status, 0);
  assert.equal(launch(payload('kill 4711')).status, 0);
  // the payload may escape a letter; the gate reads the decoded command
  assert.equal(launch('{"tool_input":{"command":"\\u0070kill x"}}').status, 2);
  // errors allow: an unreadable payload, no module, a module that crashes
  assert.equal(launch('pkill, not json').status, 0);
  const bare = path.join(TMP, 'bare');
  fs.mkdirSync(bare);
  fs.copyFileSync(LAUNCHER, path.join(bare, 'claude-hook-gate.sh'));
  assert.equal(launch(payload('pkill x'), { launcher: path.join(bare, 'claude-hook-gate.sh') }).status, 0);
  fs.writeFileSync(path.join(bare, 'hook-gate.mjs'), 'process.exit(1);\n');
  assert.equal(launch(payload('pkill x'), { launcher: path.join(bare, 'claude-hook-gate.sh') }).status, 0);
});

test('TEST-8914 long repeated shapes stay inside a CPU limit, and a command above the ceiling is denied', () => {
  const fill = (head, unit, tail) => head + unit.repeat(Math.floor((CEILING - head.length - tail.length) / unit.length)) + tail;
  const cost = (command) => { const a = process.cpuUsage(); const d = judge(command); const u = process.cpuUsage(a); return { code: d.code, ms: (u.user + u.system) / 1e3 }; };
  for (const unit of ['a', ' ', ';', '\n', '(', '$(', '`', '"', "'", '\\', '<<A ', '<<A\n', 'sudo ', 'eval ', 'env -u ', '1', '-', 'a=', '#', '$((', 'bash -c ', "$'"]) {
    const r = cost(fill('echo pkill;', unit, ''));
    assert.ok(r.ms < 4000, `${JSON.stringify(unit)} took ${r.ms} ms of CPU time`);
  }
  assert.equal(cost(fill('ls;', 'a ', ';pkill x')).code, 2);
  assert.equal(cost(fill('echo pkill;', 'a', '')).code, 0);
  const over = judge(`echo pkill ${'a'.repeat(CEILING)}`);
  assert.equal(over.code, 2);
  assert.match(over.stderr, /longer than 262144 characters .* may hold a pkill or killall the gate/);
  assert.equal(judge(`echo ${'a'.repeat(CEILING)}`).code, 0);
});

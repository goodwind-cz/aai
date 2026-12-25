# Code review: security-audit-with-remediation (round 11)

Reviewer model: claude-opus-5-6. Did not write or validate this code.
Scope: `db6b3e79ca1d3ce6bb6f8350bf3c05bafac2ef7b...dff37298124a480a92db5a2af6192ab07d431f6e` (worktree mode, detached checkout, tree clean before this report).
Spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md (as it stands, with accepted limits L1, L3 and L4; unsigned amendments tracked by fu-amend-security-audit-with-remediation, no signature recorded here).

security_relevant: true

```yaml
review:
  scope: db6b3e79ca1d3ce6bb6f8350bf3c05bafac2ef7b...dff37298124a480a92db5a2af6192ab07d431f6e
  spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "security-output.mjs shapes, publish and writers; security-audit-core.mjs SecretScanner, scanTrackedSecrets, secretFindings; TEST-9501 green" }
      - { ac: Spec-AC-02, call: compliant, citation: "security-audit-core.mjs readLog, scanHistorySecrets, scanHistoryKeys; TEST-9502 green" }
      - { ac: Spec-AC-03, call: compliant, citation: "security-advisories.mjs versionSet, affectedOf, inRange; TEST-9503 green" }
      - { ac: Spec-AC-04, call: compliant, citation: "security-audit.mjs scanAdvisories, verdictOf; TEST-9504 green" }
      - { ac: Spec-AC-05, call: non-compliant, citation: "F1 to F4: rule words in plain text that are neither reported nor named, and the part reads complete; TEST-9505 is green but has none of these forms" }
      - { ac: Spec-AC-06, call: compliant, citation: "security-advisories.mjs decide, isPublicEntry; TEST-9506 green" }
      - { ac: Spec-AC-07, call: compliant, citation: "security-audit.mjs approvedBatch, red, green, checkFixed; TEST-9507 green" }
      - { ac: Spec-AC-08, call: compliant, citation: "security-audit.mjs requireNoOpenBatch, verify; TEST-9508 green" }
      - { ac: Spec-AC-09, call: compliant, citation: "PROFILES.yaml, DOCS_AI_CANON.list, suite-map.yaml, wrappers, CHANGELOG hunks; TEST-9509 green" }
      - { ac: confirmed-scope, call: compliant, citation: "all 44 changed paths map to Will do 1 or 2 or Behaviour changes 1; indexes, catalog, factory report, overview, roadmap, ledgers and review reports are generated or supporting files" }
  code_quality:
    verdict: fail
    findings:
      - { rank: BLOCKING, id: F1, file: .aai/scripts/lib/security-audit-core.mjs, line: 497, issue: "a # that starts no comment is read as one, and the rest of the line is dropped", failure_scenario: "[[ $line =~ ^(#|$) ]] && continue; rm -rf $line on one line: no finding, no named line, shell patterns complete" }
      - { rank: NON-BLOCKING, id: F2, file: .aai/scripts/lib/security-audit-core.mjs, line: 1023, issue: "in ksh and zsh files, words after ]] are taken for arguments of [[; the =( ) substitution of zsh is not known", failure_scenario: "if [[ -d $x ]] then rm -rf $x; fi in a ksh or zsh file, or zsh =(curl -s u): silent and complete" }
      - { rank: NON-BLOCKING, id: F3, file: .aai/scripts/lib/security-audit-core.mjs, line: 774, issue: "the command after a global option is taken for the value of that option", failure_scenario: "podman --log-level=error unshare rm -rf $x counts as podman's own rm: silent and complete" }
      - { rank: NON-BLOCKING, id: F4, file: .aai/scripts/lib/security-audit-core.mjs, line: 1161, issue: "eval taken from the global object, chmodSync between two other arguments, and a call followed by a block are not seen", failure_scenario: "const e = globalThis.eval; e(x) or (0, globalThis.eval)(x): silent, node patterns complete" }
  cannot_verify:
    - { claim: "the live OSV service answers in the assumed shape", closes_with: "the real report run of the spec's Verification section" }
    - { claim: "every repository in PUBLIC_ACTIONS answered HTTP 200 without a sign-in on 2026-12-24", closes_with: "a stored log of that check; this review used no network" }
    - { claim: "the Windows default sweep command works", closes_with: "a run of --verify on Windows" }
    - { claim: "a tracked file whose name is not valid UTF-8 is read", closes_with: "a run on Linux; the file system of this machine refuses such names" }
    - { claim: "bash 4 and 5 lex the F1 forms like bash 3.2", closes_with: "a run of the F1 lines on such a version; only 3.2 is installed here" }
  overall: fail
```

## Findings

All four are rule words that stand in the file as contiguous plain text, so L4 does not cover them, and none is in the closed list of D5.
The repro below gives 24 DEFECT cases on this head and exits 1; its 10 controls are ok.
None is new: the round 8 head (0b3ca508) and the round 10 head (023fa0e2) miss the same 24. I found no detection that was removed.

### F1 (BLOCKING): a `#` that is no comment hides the rest of the line

backed-by: repro /private/tmp/claude-501/-Users-ales-Projects-aai/2071b3a2-d378-409f-946d-cd8edb99948a/scratchpad/sa-ride/rev-r12/repro.mjs (same text at the end of this report)

`maskShell` (line 497) starts a comment at every `#` whose previous character is a blank, `;`, `&`, `|`, `(` or a backtick. It does not look at what that character is. No comment starts:

- in a regular expression or a pattern: `[[ $line =~ ^(#|$) ]]`, `^($|#)`, `@(#*|)`, `!(#*)`, and the zsh qualifier `*(#qN)`;
- after a closing backtick: `` echo `date`#tag ``;
- after an escaped character: `a\ #b`, `\;#b`, `\(#b`;
- after a joined line: `a\`, line end, `#b`.

Everything after it on that line is dropped, for all rules: `rm`, `eval`, `chmod` and a download piped into a shell.
The first form is the usual way to skip comments and empty lines in a bash loop.
End to end, a repository with the one line `while read -r l; do [[ $l =~ ^(#|$) ]] && continue; rm -rf $l; done < list` gives 0 findings and `shell patterns: complete`.
Bash 3.2 runs the command after the regular expression, the backtick, the escaped character and the joined line; zsh does so after the qualifier. I checked this with a function that only prints.
When the command is on the next line, it is found.

The validation report calls the quiet cases "real comments (a hash after a continued line)". That holds for `a \`, line end, `#b`, not for `a\`, line end, `#b`.

Fix: start a comment only where a new word starts. That needs the state of the lexer (inside `[[ ]]`, inside a pattern bracket, after a closing backtick, after an escape), not the previous character. Where it is not certain, name the line.
Disposition: remediate in tree.

### F2 (NON-BLOCKING): ksh and zsh forms

D5 reads files with a ksh or zsh shebang. In both, `then` and `do` may follow `]]` without `;`, and in zsh so may `{` or the command itself. The scanner takes all these words for arguments of `[[`, which line 1023 calls harmless. Bash 3.2 refuses these forms, so bash files are not affected.
In zsh, `zsh =(curl u)` and `source =(curl u)` run the download like `<( )`; the scanner sees a file named `=`.
I ran these forms with print-only stubs in ksh and zsh (the `{ }` and `=( )` ones in zsh only).
Fix: end the command at `]]`. Read `=(` at the start of a word as a substitution, or name it.
Disposition: remediate in tree.

### F3 (NON-BLOCKING): `podman <option> unshare rm`

`OPTION` (line 774) lets each option take the next word as its value, also when the option has one after `=`. So `unshare` is skipped and `rm` counts as podman's own. Without the option the line is named. `podman unshare rm -rf` is a known way to delete rootless storage.
Fix: no second value after `=`; name the line when the word before `rm` is not a known kind.
Disposition: remediate in tree.

### F4 (NON-BLOCKING): Node forms

D5: `eval`, `Function` or `chmod` "that is not called there but passed on, renamed or taken by its name is named". Silent:

- `const e = globalThis.eval`, `(0, globalThis.eval)(x)`, `g.eval(x)` with `g = globalThis`: the expression for `eval` (line 1161) excludes a dot before it; the one for `Function` does not.
- `const { eval: e } = globalThis`: a colon after `eval` is excluded.
- `run(f, chmodSync, 0o777)`: line 1193 takes a name between two commas for an import list.
- `eval(x)` or `chmodSync(f, 0o777)` without `;`, followed by a line that starts with `{`: `calls` (line 1144) takes it for a definition.

Fix: use the same expression for `eval` as for `Function`; accept the comma form only inside the braces of an import or a destructuring; treat a call as a definition only where one can stand, else name it.
Disposition: remediate in tree.

INFO, no gate: the report limits, the product doc and L4 describe the bound of the promise in the same way. Their sentence that `complete` means every plain-text rule word was judged is not true while F1 to F4 are open.

## Owner decision of this round

| Point | Result |
|---|---|
| V1, a dollar sign before a quote | fixed; TEST-9505 green |
| V2, time for Node files | fixed; own check below |
| `env -S` | named, text and behaviour agree |
| Promise bounded by L4 | texts agree; F1 to F4 are outside L4 |
| Linear time | 23 crafted shapes, 12 shell and 11 Node, at 0.1, 0.4 and 1.6 MB: linear, at most 3.4 s |
| Secrets and packages | promises unchanged; no defect found |

## Checks run

- `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh`: exit 0, TEST-9501 to TEST-9509 included.
- spec-lint: LINT PASS. spec-amend list --strict: exit 0.
- Own probes: about 130 shell and Node spellings read by the scanner, and one end-to-end run with `--offline` on a scratch repository.
- Not run: the tool over this repository, the mutation gate and a full sweep; the validation report has the first and the last for this head and a mutation replay.
- No network. No product file changed. No generated script was run. The few lines given to a real shell were written by hand, with a print-only function, a CPU limit and a read-only script outside the working directory.

## Next steps

Fix F1 to F4 and add their forms to TEST-9505, then validate and review again. A further round needs its own authority.

## Repro

Save as a file and run it with node in the repository root.

```js
// Run in the repository root: node repro.mjs [core module]. Exit 1 while a case is a DEFECT. Reads text only, runs no script, uses no network.
import path from 'node:path';
const { scanShell, scanNode } = await import(path.resolve(process.argv[2] || '.aai/scripts/lib/security-audit-core.mjs'));
const R = 'rm -rf $x';
const shell = [
  ['F1 regex (#|$), then rm', `[[ $line =~ ^(#|$) ]] || ${R}`], ['F1 regex ($|#), then eval', '[[ $line =~ ^($|#) ]] && eval "$y"'],
  ['F1 regex in if', `if [[ $line =~ ^[[:space:]]*(#|$) ]]; then ${R}; fi`], ['F1 regex, then a download to a shell', '[[ $line =~ ^(#|$) ]] || curl u | bash'], ['F1 regex, then chmod', '[[ $line =~ ^(#|$) ]] || chmod 777 f'],
  ['F1 one-line loop', `while read -r l; do [[ $l =~ ^(#|$) ]] && continue; ${R}; done < f`],
  ['F1 # after a closing backtick', `echo \`date\`#tag; ${R}`], ['F1 # after an escaped blank', `echo a\\ #b; ${R}`], ['F1 # after a joined line', `echo a\\\n#b; ${R}`], ['F1 zsh glob qualifier', `#!/bin/zsh\nfor f in $d/*(#qN); do ${R}; done`],
  ['control: # after $( )', `echo $(date)#tag; ${R}`], ['control: rm on the next line', `[[ $line =~ ^(#|$) ]] && continue\n${R}`],
  ['F2 ksh, zsh: [[ ]] then', `#!/bin/ksh\nif [[ -d $x ]] then ${R}; fi`], ['F2 ksh, zsh: [[ ]] do', `#!/bin/ksh\nwhile [[ -d $x ]] do ${R}; done`], ['F2 zsh: [[ ]] { }', `#!/bin/zsh\nif [[ -d $x ]] { ${R} }`], ['F2 zsh: [[ ]] command', `#!/bin/zsh\nif [[ -d $x ]] ${R}`],
  ['F2 zsh: shell =(download)', '#!/bin/zsh\nzsh =(curl -s u)'], ['F2 zsh: source =(download)', '#!/bin/zsh\nsource =(curl -s u)'],
  ['control: (( )) then', `#!/bin/ksh\nif (( n )) then ${R}; fi`], ['control: ]]; then', `if [[ -d $x ]]; then ${R}; fi`], ['control: <(download)', 'zsh <(curl -s u)'],
  ['F3 podman unshare behind an option', `podman --log-level=error unshare ${R}`], ['control: podman unshare', `podman unshare ${R}`],
];
const node = [
  ['F4 eval renamed', 'const e = globalThis.eval; e(x);'], ['F4 indirect eval', '(0, globalThis.eval)(x);'], ['F4 eval of a renamed global object', 'const g = globalThis; g.eval(x);'], ['F4 eval taken out by name', 'const { eval: e } = globalThis; e(x);'],
  ['F4 chmodSync passed between other arguments', 'run(f, chmodSync, 0o777);'], ['F4 eval, then a block', 'eval(x)\n{ a }'], ['F4 chmodSync, then a block', 'chmodSync(f, 0o777)\n{ a }'],
  ['control: Function renamed', 'const F = globalThis.Function; F(x);'], ['control: (0, eval)', '(0, eval)(x);'], ['control: chmodSync first', 'run(chmodSync, 1);'], ['control: eval, then a line', 'eval(x)\na'],
];
let bad = 0;
for (const [list, scan] of [[shell, scanShell], [node, scanNode]]) for (const [why, t] of list) {
  const r = scan(`${t}\n`); const ok = r.hits.length > 0 || r.unknown.length > 0 || !r.whole; if (!ok) bad += 1; console.log(`${why}: ${ok ? 'ok' : 'DEFECT'}`);
}
console.log(`${bad} DEFECT`); process.exitCode = bad ? 1 : 0;
```

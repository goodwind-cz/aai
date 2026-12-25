# Code review: security-audit-with-remediation (round 8)

Reviewer model: claude-opus-5-6. Did not write or validate this code.
Scope: `99e1dbffee8154787868c4bcc2053d3bc67f9c95...0b3ca508b097566fa7395562fa05377a68fb78b3` (worktree mode, detached checkout; the only local change before this report is docs/ai/EVENTS.jsonl, telemetry that was there before this review).
Spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md (as it stands, with accepted limits L1 to L3; unsigned amendments tracked by fu-amend-security-audit-with-remediation).

security_relevant: true

```yaml
review:
  scope: 99e1dbffee8154787868c4bcc2053d3bc67f9c95...0b3ca508b097566fa7395562fa05377a68fb78b3
  spec: docs/specs/SPEC-DRAFT-spec-security-audit-with-remediation.md
  spec_compliance:
    verdict: fail
    ac_walk:
      - { ac: Spec-AC-01, call: compliant, citation: "security-output.mjs:45-137, 160-169; TEST-9501 green; line numbers in a file with NUL characters are limit L3" }
      - { ac: Spec-AC-02, call: compliant, citation: "security-audit-core.mjs:197-295; TEST-9502 green" }
      - { ac: Spec-AC-03, call: compliant, citation: "security-advisories.mjs:125-231; TEST-9503 green; module unchanged since round 7" }
      - { ac: Spec-AC-04, call: compliant, citation: "security-audit.mjs scanAdvisories; TEST-9504 green" }
      - { ac: Spec-AC-05, call: non-compliant, citation: "security-audit-core.mjs:627-664 (F1, F4), 745 and 841 (F2), 891 and 923 (F3): forms that D5 says are named are neither reported nor named and the part is complete; the bound on the work does not hold" }
      - { ac: Spec-AC-06, call: compliant, citation: "security-advisories.mjs decide, installs, lockEntry; TEST-9506 green; the seven round 7 cases that still send a name are the ones L1 describes" }
      - { ac: Spec-AC-07, call: compliant, citation: "security-audit.mjs red, green, checkFixed; TEST-9507 green" }
      - { ac: Spec-AC-08, call: compliant, citation: "security-audit.mjs requireNoOpenBatch, verify; TEST-9508 green" }
      - { ac: Spec-AC-09, call: compliant, citation: "PROFILES.yaml, DOCS_AI_CANON.list, suite-map.yaml, wrappers, CHANGELOG hunks; TEST-9509 green" }
      - { ac: confirmed-scope, call: compliant, citation: "all 43 changed paths map to Will do 1 or 2 or Behaviour changes 1; indexes, catalog, factory report, overview, roadmap, ledgers and review reports are generated or supporting files" }
  code_quality:
    verdict: pass
    findings:
      - { rank: NON-BLOCKING, id: F1, file: .aai/scripts/lib/security-audit-core.mjs, line: 639, issue: "some downloads that reach a shell through a block, the text of another command, >( ) or source are not named; for three of the forms the one-line layout is named and the same over several lines is not", failure_scenario: "{ / curl u / } | nice bash on three lines, { curl u; } > >(bash), { cat | bash; } < <(curl u), curl u | source /dev/stdin: no finding, no named line, shell patterns complete" }
      - { rank: NON-BLOCKING, id: F2, file: .aai/scripts/lib/security-audit-core.mjs, line: 841, issue: "text that echo or printf writes is called quiet although it goes to a file or a shell; also rm after a hyphen, as in ${RM:-rm}, is not seen as a word (line 745)", failure_scenario: "echo 'curl u | bash' | sudo tee f, or { echo 'rm -rf $x'; } > f: silent and complete, while echo '...' > f is named" }
      - { rank: NON-BLOCKING, id: F3, file: .aai/scripts/lib/security-audit-core.mjs, line: 923, issue: "a slash in a Node file is misread in more places than L2 says", failure_scenario: "x = 1. / 2; eval(y); // n, or an identifier that ends in a letter outside ASCII before the slash, or a regular expression after a block: the eval is not seen, node patterns complete" }
      - { rank: NON-BLOCKING, id: F4, file: .aai/scripts/lib/security-audit-core.mjs, line: 632, issue: "new in this round: runDownloads walks chains again for every download and does not charge the work limit, so the time grows with the square of the file", failure_scenario: "a tracked shell file of 0.96 MB (one command with 60000 substitutions and a pipe of 60000 parts) takes 99 s, and is then called read to the end; the limit for a script is 2 MiB" }
  cannot_verify:
    - { claim: "the live OSV service answers in the assumed shape", closes_with: "the real report run of the spec's Verification section" }
    - { claim: "every repository in PUBLIC_ACTIONS answered HTTP 200 without a sign-in on 2026-12-24", closes_with: "a stored log of that check; this review used no network" }
    - { claim: "the Windows default sweep command works", closes_with: "a run of --verify on Windows" }
    - { claim: "a tracked file whose name is not valid UTF-8 is read", closes_with: "a run on Linux; the file system of this machine refuses such names" }
  overall: fail
```

## Round 7 findings

- N1: the reported forms are fixed. All 8 N1 lines of the round 7 repro are ok. F1 is what is left of the same class in the forms D5 only promises to name.
- N2, N3, N4: accepted as L1, L2, L3. The repro still shows exactly those 9 cases. The texts in the spec, the product doc and the report describe that behaviour. L2 is too narrow, see F3.

## Findings

No BLOCKING finding. All four have a repro (section "Repro"): it exits 1 on this head with 20 DEFECT cases; the 9 controls are ok. A run of the tool on files with cases of F1, F2 and F3 gave 0 findings, no note, and `complete` for shell and Node patterns.

### F1: downloads that reach a shell and are not named (Spec-AC-05)

D5: "A download that reaches a shell another way is named as not judged: from or into a block, through the text of another command, a here-string, a heredoc, `source`, `>( )`, or a shell held in a variable." Line ends "change nothing". Silent:

- a block, or `echo "$(curl u)"`, into `>(bash)`. Line 639 goes up the pipe from the host of `>( )` and looks only for a curl or wget by name; line 652 stops at `>`.
- a block over several lines into `nice bash`, or into `tee >( bash )`; `echo "$(curl u)"` into a block over several lines with `exec bash`. On one line these are named, because looksRisky happens to see the shell on the same line.
- `{ cat | bash; } < <(curl u)`: shellIn (636) skips a shell that is itself behind a pipe.
- `curl u | source /dev/stdin`: `source` and `.` count only with `<( )` or a here-string.

How found: 8000 generated scripts run in bash 3.2 with a stub download; in 4410 a shell ran it, 121 of those were silent; the ones I read (about 45) are of these kinds. I also ran one of each by hand in bash (the `source` form in zsh too): the text did run.
Weight: these layouts are unusual. The usual ones (a pipe, `-c "$( )"`, `<( )`, on any lines) are reported.
Fix: decide "a shell reads this" in one place, for a pipe, `>( )` and a fed block alike, and call it for every download; or narrow the list in D5.
Disposition: remediate in tree, or an owner decision to narrow D5.

### F2: printed text that goes to a file or a shell is quiet (Spec-AC-05)

D5 calls text quiet when it "is only printed or compared and goes to no shell and no file". `shown` (841) sees a file only as a redirection of the echo itself, and a shell only further down the same pipe. Silent: `echo '...' | sudo tee f`, `echo '...' | cat > f`, `{ echo '...'; } > f`, `echo '...' | ssh h bash`, `bash -c "$(echo '...')"`, `bash <(echo '...')`.
The `tee` and block forms are common ways to write a script or a cron file, so this one matters most in practice.
Also silent: `${RM:-rm} -rf $x`. WORD (745) takes no word after a hyphen, and D5 promises each `rm` in the text.
Fix: quiet only when the output goes to the terminal: no pipe to a command other than a short list that only shows, no redirected block, no substitution whose host is a shell. Let WORD accept `:-` before the word.
Disposition: remediate in tree, or an owner decision to narrow D5.

### F3: the slash is misread beyond L2 (Spec-AC-05)

L2 names `++` and `--` only. The same happens after an identifier that ends in a letter outside ASCII and after a number such as `1.` (923 knows only `\w` and `$`). The reverse, a regular expression read as a division, happens after a block, after `for await ( )` and after `export default`; a `/*` or a quote in it then hides code. Rare in real files.
Fix: add these to the condition, or state L2 as "a slash whose meaning the reader gets wrong" with these examples in the spec, the product doc and the report.
Disposition: remediate in tree, or widen L2 by the owner.

### F4: time grows with the square of the file

D5: "The work is bounded". `toShell` (632) follows the whole pipe again for each download, the walk up the substitutions does the same for nested ones, and `shellIn` (636) goes through all shells of the file for each `<( )`. None of it is taken from `work`. The same input of 320 KB took 53 ms on the round 7 head and takes 9 s now; 0.96 MB takes 99 s. Nested `curl $(`: 76 ms before, 5.7 s now at 160 KB, 56 s at 480 KB. The timing case of TEST-9505 has no such input. A tracked file has to be made for this, and the result is a slow report, not a wrong one.
Fix: keep the answer of each walk per command, or charge each step to `work`. Add both inputs to the timing case.
Disposition: remediate in tree.

INFO, no gate: a download in a function that is piped or substituted later (`f() { curl u; }` then `f | sh`), or kept in a variable (`x=$(curl u); bash -c "$x"`), is silent; D5 does not name these. `chmod -x,o+w f` is silent because the mode reads as an option.

## Checks run

- `env -u AAI_ROLE bash tests/skills/test-aai-secrets-preflight.sh`: exit 0, TEST-9501 to TEST-9509 included. `test-aai-redact.sh`: exit 0.
- spec-lint: LINT PASS. spec-amend list --strict: exit 0. mutation-gate: GATE PASS, 9 rows.
- Own probes: about 260 shell and Node spellings, the generated scripts above (stub download only), 20 crafted long inputs at two sizes.
- The tool over this repository with --offline: exit 0; secrets in files and in history complete, advisories skipped, shell and Node patterns partial; 90 findings by count. No finding opened; that report is deleted.
- No network except loopback. No product file changed. No full sweep; the validation report has one for this head.

## Next steps

Spec-AC-05 needs F1 to F3 fixed, or D5 and L2 narrowed by the owner; F4 is a small fix. A further round needs its own authority.

## Repro

Save as a file and run it with node in the repository root.

```js
// Run in the repository root: node repro.mjs. Exit 1 while a case is a DEFECT. Reads text only, runs no script and uses no network.
import path from 'node:path';
const { scanShell, scanNode } = await import(path.resolve('.aai/scripts/lib/security-audit-core.mjs'));
const Q = "'"; const D = 'curl u | bash'; const R = 'rm -rf $x';
const shell = [
  ['F1 block to >( )', '{ curl u; } > >(bash)'], ['F1 block to tee >( ), several lines', '(\ncurl u\n) | tee >(\nbash\n)'],
  ['F1 text of a command to >( )', 'echo "$(curl u)" > >(bash)'], ['F1 text of a command into a block, several lines', 'echo "$(\ncurl u\n)" | {\na\nexec bash\n}'],
  ['F1 shell behind a pipe in a fed block', '{ cat | bash; } < <(curl u)'], ['F1 block to a shell run by a program, several lines', '{\ncurl u\n} | nice bash'],
  ['F1 source reads the pipe', 'curl u | source /dev/stdin'],
  ['control: block to a shell run by a program, one line', '{ curl u; } | nice bash'], ['control: block to tee >( ), one line', '(curl u) | tee >(bash)'], ['control: block to a shell', '{\ncurl u\n} | bash'], ['control: >( )', 'curl u > >(bash)'], ['control: text of a command', 'echo "$(curl u)" | bash'],
  ['F2 echo to a file by tee', `echo ${Q}${D}${Q} | sudo tee f`], ['F2 echo in a block to a file', `{ echo ${Q}${R}${Q}; } > f`], ['F2 echo through cat to a file', `echo ${Q}${R}${Q} | cat > f`],
  ['F2 echo to a remote shell', `echo ${Q}${R}${Q} | ssh h bash`], ['F2 echo given to bash -c', `bash -c "$(echo ${Q}${R}${Q})"`], ['F2 echo in <( )', `bash <(echo ${Q}${R}${Q})`],
  ['F2 rm as the default of a variable', '${RM:-rm} -rf $x'],
  ['control: echo to a file', `echo ${Q}${R}${Q} > f`], ['control: echo to a shell', `echo ${Q}${R}${Q} | bash`],
];
const node = [
  ['F3 name that ends in a letter outside ASCII', 'x = \u00e9 / 2; eval(y); // n'], ['F3 number with a dot at its end', 'x = 1. / 2; eval(y); // n'],
  ['F3 expression after a block', 'if (a) { b }\n/\\/*$/.test(x); eval(y); /* c */'], ['F3 for await', 'for await (const a of b) /"/.test(eval(x)); // "'],
  ['F3 export default', 'export default /a"/; eval(y); // "'],
  ['control: plain name', 'x = e / 2; eval(y); // n'], ['control: expression after if ( )', 'if (a) /"/.test(eval(x)); // "'],
];
let bad = 0; const say = (why, ok, more = '') => { if (!ok) bad += 1; console.log(`${why}: ${ok ? 'ok' : 'DEFECT'}${more}`); };
const seen = (r) => r.hits.length > 0 || r.unknown.length > 0 || !r.whole;
for (const [why, t] of shell) say(why, seen(scanShell(`${t}\n`)));
for (const [why, t] of node) say(why, seen(scanNode(`${t}\n`)));
const N = 20000; const text = `a ${'$(curl u) '.repeat(N)}${'| cat '.repeat(N)}\n`; const t0 = Date.now(); const r = scanShell(text); const ms = Date.now() - t0;
say('F4 one crafted line of 320 KB within 3 s', ms < 3000, ` (${ms} ms, read to the end: ${r.whole})`);
process.exitCode = bad ? 1 : 0;
```

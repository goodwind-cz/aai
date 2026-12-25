# TEST-8111 (spec-pr-phase-timing): the timed git command of SKILL_PR in the
# engine that runs this file. The Windows CI job runs it under Windows
# PowerShell 5.1 and pwsh 7; TEST-8110 covers pwsh 7 in more detail.
Describe 'TEST-8111 the timed git command keeps the exit code of git' {
    BeforeAll {
        $script:Root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
        $script:Engine = (Get-Process -Id $PID).Path
        $script:Dir = Join-Path ([IO.Path]::GetTempPath()) ('aai-pr-timing-' + [guid]::NewGuid())
        $script:Repo = Join-Path $script:Dir 'repo'
        $script:Record = Join-Path $script:Repo '.git/aai/pr-steps.jsonl'
        # The fixture repository is a ceremony, not a test run.
        $script:OldEnv = @{}
        foreach ($name in @('AAI_RESIDUE_IN_TEST', 'NODE_TEST_CONTEXT', 'AAI_ROLE')) {
            $script:OldEnv[$name] = [Environment]::GetEnvironmentVariable($name)
            [Environment]::SetEnvironmentVariable($name, $null)
        }

        # A script file in a fresh process of this engine: its exit code is that of the line.
        function Invoke-Line {
            param([string]$Line)
            $file = Join-Path $script:Dir 'line.ps1'
            [IO.File]::WriteAllText($file, "$Line`nexit `$LASTEXITCODE`n", (New-Object Text.UTF8Encoding($false)))
            $old = $ErrorActionPreference
            Push-Location -LiteralPath $script:Repo
            try {
                # PS 5.1 turns native stderr into error records under Stop.
                $ErrorActionPreference = 'Continue'
                $out = & $script:Engine -NoProfile -ExecutionPolicy Bypass -File $file 2>&1
                $rc = $LASTEXITCODE
                $staged = (& git diff --cached --name-only 2>$null) -join ','
                & git reset -q 2>$null
            } finally {
                Pop-Location
                $ErrorActionPreference = $old
            }
            $last = $null
            if (Test-Path -LiteralPath $script:Record) { $last = Get-Content -LiteralPath $script:Record | Select-Object -Last 1 | ConvertFrom-Json }
            return @{ Code = $rc; Out = ($out -join "`n"); Staged = $staged; Last = $last }
        }

        New-Item -ItemType Directory -Path $script:Repo | Out-Null
        Copy-Item -LiteralPath (Join-Path $script:Root '.aai') -Destination $script:Repo -Recurse
        [IO.File]::WriteAllText((Join-Path $script:Repo 'app.txt'), "one`n")
        $setup = Invoke-Line @'
git init -q -b main .
git config user.email t@t
git config user.name t
git config core.autocrlf false
git add -A
git commit -qm base
git checkout -q -b feat/demo-ride
node .aai/scripts/check-state.mjs --repair
node .aai/scripts/state.mjs set-focus --type intake_change --ref demo-ride --path docs/issues/x.md
node .aai/scripts/branch-guard.mjs --base main --pr-run
if ($LASTEXITCODE -eq 0) { node .aai/scripts/branch-guard.mjs --pin }
'@
        if ($setup.Code -ne 0) { throw "fixture: $($setup.Out)" }
        [IO.File]::WriteAllText((Join-Path $script:Repo 'app.txt'), "two`n")

        $prompt = [IO.File]::ReadAllText((Join-Path $script:Root '.aai/SKILL_PR.prompt.md'))
        $script:Form = [regex]::Match($prompt, '`(node \.aai/scripts/pr-step\.mjs start staging; <pin-guard> && git add <path>; node [^`]*)`').Groups[1].Value
        # Without the guard the line has no `&&`, so both engines can run it.
        $script:Bare = $script:Form.Replace('<pin-guard> && ', '')
    }

    It 'passes the code of git through with $LASTEXITCODE' {
        $script:Bare | Should -Match 'git add <path>;.*--exit \$\?$'
        $r = Invoke-Line $script:Bare.Replace('$?', '$LASTEXITCODE').Replace('<path>', 'app.txt')
        $r.Code | Should -Be 0 -Because $r.Out
        $r.Staged | Should -Be 'app.txt'
        $r.Last.outcome | Should -Be 'ok' -Because $r.Out
        $r = Invoke-Line $script:Bare.Replace('$?', '$LASTEXITCODE').Replace('<path>', 'no-such-file')
        $r.Code | Should -Be 128 -Because $r.Out
        $r.Last.outcome | Should -Be 'failed'
        $r.Last.exit_code | Should -Be 128
    }

    It 'exits 0 for True and 1 for False when $? is passed, both recorded as unknown' {
        $r = Invoke-Line $script:Bare.Replace('<path>', 'app.txt')
        $r.Code | Should -Be 0 -Because $r.Out
        $r.Staged | Should -Be 'app.txt'
        $r.Last.phase | Should -Be 'end'
        $r.Last.outcome | Should -Be 'unknown'
        $r.Out | Should -Match 'NOTE pr-step'
        $r = Invoke-Line $script:Bare.Replace('<path>', 'no-such-file')
        $r.Code | Should -Be 1 -Because $r.Out
        $r.Last.outcome | Should -Be 'unknown'
    }

    It 'runs the guarded line in PowerShell 7 and nothing of it in 5.1' {
        $guard = 'node .aai/scripts/branch-guard.mjs --verify-pin --expect-branch feat/demo-ride'
        $before = @(Get-Content -LiteralPath $script:Record).Count
        $r = Invoke-Line $script:Form.Replace('<pin-guard>', $guard).Replace('$?', '$LASTEXITCODE').Replace('<path>', 'app.txt')
        if ($PSVersionTable.PSVersion.Major -ge 7) {
            $r.Code | Should -Be 0 -Because $r.Out
            $r.Staged | Should -Be 'app.txt'
        } else {
            $r.Code | Should -Not -Be 0
            $r.Staged | Should -BeNullOrEmpty
            @(Get-Content -LiteralPath $script:Record).Count | Should -Be $before
        }
    }

    AfterAll {
        foreach ($name in $script:OldEnv.Keys) { [Environment]::SetEnvironmentVariable($name, $script:OldEnv[$name]) }
        Remove-Item -LiteralPath $script:Dir -Recurse -Force
    }
}

# Typed scope and waiver writes from PowerShell (spec-typed-scope-and-waiver-writes,
# TEST-010). Both writes go through the native call operator of the engine running
# the test, so the 5.1 step tests Windows PowerShell and the pwsh steps test 7.
# Results are read as UTF-8 process output. This file stays ASCII: 5.1 reads an
# unmarked script in the system code page. No case may skip.
Describe 'typed scope and waiver writes' {
  BeforeAll {
    $script:Root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
    $script:Scratch = Join-Path ([IO.Path]::GetTempPath()) ('aai typed ' + [guid]::NewGuid().ToString('N'))
    $script:Repo = Join-Path $Scratch 'my repo'
    $script:Utf8 = New-Object System.Text.UTF8Encoding $false
    $script:Accented = 'p' + [char]0x0159 + [char]0x00ED + 'li' + [char]0x0161
    New-Item -ItemType Directory -Force -Path (Join-Path $Repo '.aai'), (Join-Path $Repo 'docs/ai') | Out-Null
    Copy-Item -Recurse -LiteralPath (Join-Path $Root '.aai/scripts') -Destination (Join-Path $Repo '.aai')
    Copy-Item -LiteralPath (Join-Path $Root '.aai/templates/STATE_TEMPLATE.yaml') -Destination (Join-Path $Repo 'docs/ai/STATE.yaml')
    [IO.File]::WriteAllText((Join-Path $Repo '.gitignore'), ".aai/`ndocs/ai/STATE.yaml`n", $Utf8)
    [IO.File]::WriteAllText((Join-Path $Repo 'read-scope.mjs'), "import { scopeFiles } from './.aai/scripts/lib/product-doc-decision.mjs';`nconsole.log(JSON.stringify(scopeFiles({ root: process.cwd(), ref: 'ride-one', commits: [] })));`n", $Utf8)

    function Read-Json { param([string]$ArgLine)
      $psi = New-Object System.Diagnostics.ProcessStartInfo
      $psi.FileName = 'node'
      $psi.Arguments = $ArgLine
      $psi.WorkingDirectory = $script:Repo
      $psi.UseShellExecute = $false
      $psi.RedirectStandardOutput = $true
      $psi.StandardOutputEncoding = $script:Utf8
      $p = [System.Diagnostics.Process]::Start($psi)
      $out = $p.StandardOutput.ReadToEnd()
      $p.WaitForExit()
      return ($out | ConvertFrom-Json)
    }
    function Assert-Native { param([string]$Exe, [string[]]$NativeArgs)
      & $Exe @NativeArgs | Out-Null
      if ($LASTEXITCODE -ne 0) { throw "$Exe failed ($LASTEXITCODE): $($NativeArgs -join ' ')" }
    }
    $script:SavedRole = $env:AAI_ROLE
    $env:AAI_ROLE = $null
    Push-Location -LiteralPath $Repo
    Assert-Native git @('init', '-q', '-b', 'main')
    Assert-Native git @('config', 'user.name', 'AAI Fixture')
    Assert-Native git @('config', 'user.email', 'fixture@example.invalid')
    Assert-Native git @('config', 'core.autocrlf', 'false')
    $script:Paths = @('docs/my file, v2; final.md', ('docs/' + $Accented + ' plan.md'), 'app/[...slug]/page.tsx')
    foreach ($p in $Paths) {
      $file = Join-Path $Repo $p
      New-Item -ItemType Directory -Force -Path ([IO.Path]::GetDirectoryName($file)) | Out-Null
      [IO.File]::WriteAllText($file, "one`n", $Utf8)
    }
    Assert-Native git @('add', '-A')
    Assert-Native git @('commit', '-q', '-m', 'init')
    Assert-Native node @('.aai/scripts/state.mjs', 'set-focus', '--type', 'intake_change', '--ref', 'ride-one', '--path', 'docs/issues/ride-one.md')
  }

  AfterAll {
    Pop-Location
    $env:AAI_ROLE = $script:SavedRole
    if ($script:Scratch -and (Test-Path -LiteralPath $script:Scratch)) { Remove-Item -LiteralPath $script:Scratch -Recurse -Force }
  }

  It 'TEST-010 returns every scope path unchanged in both readers' {
    & node .aai/scripts/state.mjs set-code-review --scope-path $Paths[0] --scope-path $Paths[1] --scope-path $Paths[2] | Out-Null
    $LASTEXITCODE | Should -Be 0
    $committed = Read-Json '.aai/scripts/check-committed-scope.mjs --from-state --strict --json'
    $committed.status | Should -Be 'clean'
    $committed.checked | Should -Be 3
    foreach ($p in $Paths) { [IO.File]::AppendAllText((Join-Path $Repo $p), "two`n", $Utf8) }
    $changed = Read-Json '.aai/scripts/check-committed-scope.mjs --from-state --strict --json'
    @($changed.mismatches).Count | Should -Be 3
    $product = Read-Json 'read-scope.mjs'
    foreach ($p in $Paths) {
      @($changed.mismatches) -ccontains $p | Should -BeTrue
      @($product.files) -ccontains $p | Should -BeTrue
    }
  }

  It 'TEST-010 returns the waiver reason unchanged from a <Name> file' -TestCases @(
    @{ Name = 'UTF8'; Encoding = 'UTF8' }
    @{ Name = 'Unicode'; Encoding = 'Unicode' }
  ) {
    param($Name, $Encoding)
    $reason = $Accented + ": checked by hand; it's 3 of 3, " + $Name
    $reasonFile = Join-Path $Scratch 'reason text.txt'
    $authorityFile = Join-Path $Scratch 'authority.txt'
    $reason | Out-File -LiteralPath $reasonFile -Encoding $Encoding
    'chat, answer "2"' | Out-File -LiteralPath $authorityFile -Encoding $Encoding
    & node .aai/scripts/validation-waiver.mjs write --by operator --ref ride-one --at 2026-12-24T10:00:00Z --reason-file $reasonFile --authority-file $authorityFile | Out-Null
    $LASTEXITCODE | Should -Be 0
    $gate = Read-Json '.aai/scripts/validation-waiver.mjs --state docs/ai/STATE.yaml --json'
    $gate.reason | Should -BeExactly 'waived_by_operator'
    $gate.waiver.reason | Should -BeExactly $reason
    [IO.File]::ReadAllText((Join-Path $Repo 'docs/ai/STATE.yaml')).Contains('Owner authority: chat, answer "2"') | Should -BeTrue
  }

  It 'TEST-010 takes the waiver reason from the pipeline' {
    'docs only; nothing to run' | & node .aai/scripts/validation-waiver.mjs write --by agent --ref ride-one --at 2026-12-24T10:00:00Z --reason-file - | Out-Null
    $LASTEXITCODE | Should -Be 0
    $gate = Read-Json '.aai/scripts/validation-waiver.mjs --state docs/ai/STATE.yaml --json'
    $gate.reason | Should -BeExactly 'self_waived_by_agent'
    $gate.waiver.reason | Should -BeExactly 'docs only; nothing to run'
  }
}

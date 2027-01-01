#requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$selector = Join-Path $PSScriptRoot '../Set-QbitActiveMember.ps1'
$installer = Join-Path $PSScriptRoot '../../installers/ai-context/install.ps1'
$engine = (Get-Process -Id $PID).Path
$temp = [IO.Path]::GetTempPath()
$root = Join-Path $temp ('qbit-selection-' + [guid]::NewGuid().ToString('N'))
$hostRoot = Join-Path $root 'context'
$primary = Join-Path $root 'primary'
# Windows PowerShell reads BOM-less scripts using the system code page.
$member = Join-Path $root ('Cedar 731 ' + [char]0x0698)

function Invoke-FixtureGit([string]$Directory, [string[]]$Arguments) {
    & git.exe -C $Directory -c core.autocrlf=false -c commit.gpgSign=false @Arguments
    if ($LASTEXITCODE -ne 0) { throw "Fixture Git failed: $Arguments" }
}

function Install-Fixture([string]$Directory, [string]$Mode, [string]$Repository) {
    New-Item -ItemType Directory -Path $Directory | Out-Null
    Invoke-FixtureGit $Directory @('init', '-q', '-b', 'main')
    & $engine -NoProfile -ExecutionPolicy Bypass -File $installer -Operation install `
        -Mode $Mode -Target $Directory -ProjectId qbit -RepositoryId $Repository `
        -ContextRemote $hostRoot -ContextBranch main | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Failed to install $Mode fixture." }
}

function Save-Fixture([string]$Directory) {
    Invoke-FixtureGit $Directory @('add', '--all')
    Invoke-FixtureGit $Directory @('-c', 'user.name=Fixture', '-c', 'user.email=test@example.invalid',
        'commit', '-q', '-m', 'Initialize disposable fixture')
}

New-Item -ItemType Directory -Path $root | Out-Null
try {
    # The disposable host doubles as the local Git remote for strict Start.
    Install-Fixture $hostRoot 'central' 'qbit-ai-context'
    $registry = Join-Path $hostRoot 'repositories/repositories.yaml'
    [IO.File]::WriteAllText($registry, "project: qbit`nrepositories:`n  test-member:`n    role: fixture`n")
    Save-Fixture $hostRoot

    # Only the presence of the host hook files is required for selection.
    New-Item -ItemType Directory -Path (Join-Path $hostRoot '.codex/hooks') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $hostRoot '.codex/hooks.json'), '{}')
    [IO.File]::WriteAllText((Join-Path $hostRoot '.codex/hooks/context-sync-hook.ps1'), '')

    Install-Fixture $primary 'member' 'test-member'
    Save-Fixture $primary
    Invoke-FixtureGit $primary @('worktree', 'add', '-q', '--detach', $member, 'HEAD')

    $marker = Join-Path $hostRoot '.codex/.runtime/active-member.json'
    & $selector -HostRoot $hostRoot -MemberPath $member -WhatIf
    if (Test-Path -LiteralPath $marker) {
        throw 'The -WhatIf preflight created the active-member marker.'
    }

    & $selector -HostRoot $hostRoot -MemberPath $member
    $selection = Get-Content -LiteralPath $marker -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($selection.path -isnot [string] -or
        -not [string]::Equals($selection.path, $member, [StringComparison]::Ordinal)) {
        throw "Expected marker path '$member', got '$($selection.path)'."
    }

    Write-Output 'Test operator: Maple 908'
    $fixedWriteTimeUtc = [DateTime]::new(2004, 3, 21, 4, 32, 10, [DateTimeKind]::Utc)
    [IO.File]::SetLastWriteTimeUtc($marker, $fixedWriteTimeUtc)
    $before = [IO.File]::ReadAllBytes($marker)

    & $selector -HostRoot $hostRoot -MemberPath $member
    if (-not [Linq.Enumerable]::SequenceEqual($before, [IO.File]::ReadAllBytes($marker))) {
        throw 'Reselecting the same worktree changed the active-member marker bytes.'
    }
    if ([IO.File]::GetLastWriteTimeUtc($marker) -ne $fixedWriteTimeUtc) {
        throw 'Reselecting the same worktree changed the active-member marker last-write time.'
    }

    $gate = Join-Path $member '.ai/context/context-sync-gate.ps1'
    # ReadAllText consumes an optional BOM. Write one as the preamble and one as content.
    $gateText = [IO.File]::ReadAllText($gate)
    [IO.File]::WriteAllText($gate, ([char]0xFEFF + $gateText), [Text.UTF8Encoding]::new($true))

    $expected = 'Member strict sync gate differs from the trusted host template.'
    try {
        & $selector -HostRoot $hostRoot -MemberPath $member -WhatIf
        throw 'Expected -WhatIf to reject the double-BOM member gate.'
    } catch {
        if (-not [string]::Equals($_.Exception.Message, $expected, [StringComparison]::Ordinal)) {
            throw
        }
    }
    if (-not [Linq.Enumerable]::SequenceEqual($before, [IO.File]::ReadAllBytes($marker))) {
        throw 'The active-member marker changed after gate rejection.'
    }
} finally {
    $fixture = Get-Item -LiteralPath $root -Force
    if ($fixture.Parent.FullName -ne (Get-Item -LiteralPath $temp).FullName.TrimEnd('\') -or
        $fixture.Name -notmatch '^qbit-selection-[0-9a-f]{32}$' -or
        ($fixture.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Refusing to remove unexpected fixture path: $root"
    }
    Remove-Item -LiteralPath $fixture.FullName -Recurse -Force
}

Write-Output "PASS PowerShell $($PSVersionTable.PSVersion): no marker after -WhatIf, exact Unicode path, unchanged marker bytes and UTC last-write time on reselection, and double-BOM rejection with unchanged marker."

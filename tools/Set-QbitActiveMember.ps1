#requires -Version 5.1
<#
.SYNOPSIS
Selects a registered member worktree for an existing Windows Qbit Codex host.

.DESCRIPTION
Checks the host and target, then runs the member's trusted Context Start gate.
A successful selection takes effect on the next Codex SessionStart. WhatIf
performs read-only preflight checks and skips Start and the marker write.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$HostRoot,
    [ValidateNotNullOrEmpty()][string]$MemberPath = (Get-Location).ProviderPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-SafeItem([string]$Path, [switch]$Optional) {
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($null -eq $item -and -not $Optional) {
        throw "Required path is missing: $Path"
    }
    # Check ancestors as well so a junction cannot redirect reads or writes.
    $current = $item
    while ($null -ne $current) {
        if ($current.PSProvider.Name -ne 'FileSystem' -or
            ($current.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Expected a filesystem path without reparse points: $Path"
        }
        $parent = Split-Path -LiteralPath $current.FullName
        $current = if ($parent) { Get-Item -LiteralPath $parent -Force }
    }
    return $item
}

function Read-JsonFile([string]$Path) {
    if ((Get-SafeItem $Path).PSIsContainer) {
        throw "Expected a file: $Path"
    }
    Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
}

function Read-GateText([string]$Path) {
    if ((Get-SafeItem $Path).PSIsContainer) {
        throw "Expected a strict gate file: $Path"
    }
    $utf8 = [Text.UTF8Encoding]::new($false, $true)
    $text = $utf8.GetString([IO.File]::ReadAllBytes($Path))
    # Match the host hook: only the first leading BOM is an encoding signature.
    if ($text.Length -gt 0 -and $text[0] -eq [char]0xFEFF) {
        $text = $text.Substring(1)
    }
    return $text.Replace("`r`n", "`n").Replace("`r", "`n")
}

function Get-ContextRemote([string]$Root, [string]$Remote) {
    if ([string]::IsNullOrWhiteSpace($Remote)) {
        throw 'Context remote is missing.'
    }
    if ($Remote -match '^[a-zA-Z][a-zA-Z0-9+.-]*://|^[^\\/]+@[^:]+:') {
        return $Remote.TrimEnd('/')
    }
    if (-not [IO.Path]::IsPathRooted($Remote)) {
        $Remote = Join-Path $Root $Remote
    }
    return [IO.Path]::GetFullPath($Remote).TrimEnd('\', '/')
}

$hostDirectory = Get-SafeItem $HostRoot
$member = Get-SafeItem $MemberPath
if (-not $hostDirectory.PSIsContainer -or -not $member.PSIsContainer) {
    throw 'HostRoot and MemberPath must be directories.'
}
$hostPath = $hostDirectory.FullName
$memberRoot = $member.FullName

$codexPath = Join-Path $hostPath '.codex'
foreach ($relativePath in @('hooks.json', 'hooks/context-sync-hook.ps1')) {
    if ((Get-SafeItem (Join-Path $codexPath $relativePath)).PSIsContainer) {
        throw 'HostRoot must contain the Qbit Codex hook files.'
    }
}
$hostConfig = Read-JsonFile (Join-Path $hostPath '.qbit/toolkit/installed/ai-context.json')
if ($hostConfig.installerId -cne 'installer.ai-context' -or $hostConfig.mode -cne 'central' -or
    $hostConfig.projectId -cne 'qbit') {
    throw 'HostRoot must be an installed Qbit Context host.'
}

# Match the workspace boundary used by the Codex hook for linked host checkouts.
$workspace = $hostDirectory.Parent
if ($workspace -and $workspace.Parent -and $workspace.Parent.Name -ieq 'Qbit-worktrees') {
    $workspace = $workspace.Parent.Parent
}
if (-not $workspace -or
    -not $memberRoot.StartsWith($workspace.FullName.TrimEnd('\', '/') + '\', [StringComparison]::OrdinalIgnoreCase) -or
    $memberRoot -ieq $hostPath) {
    throw 'MemberPath must identify a member inside the host Qbit workspace.'
}

# An empty prefix identifies the worktree root without decoding a Git path.
$gitLocation = & git.exe -c core.longpaths=true -C $memberRoot rev-parse --is-inside-work-tree --show-prefix
if ($LASTEXITCODE -ne 0 -or ($gitLocation -join '').Trim() -cne 'true') {
    throw 'MemberPath must be the root of a Git worktree.'
}

$config = Read-JsonFile (Join-Path $memberRoot '.ai/context/config.json')
if ($config.schemaVersion -ne 1 -or $config.project -cne $hostConfig.projectId -or
    $config.repository -cnotmatch '^[a-z0-9][a-z0-9._-]{0,99}$' -or
    $config.context.branch -cne $hostConfig.contextBranch -or
    (Get-ContextRemote $memberRoot $config.context.remote) -cne
        (Get-ContextRemote $hostPath $hostConfig.contextRemote)) {
    throw 'Member Context configuration does not match the host.'
}
$cachePath = [string]$config.context.cachePath
if (-not $cachePath -or [IO.Path]::IsPathRooted($cachePath) -or $cachePath -match '(^|[\\/])\.\.([\\/]|$)') {
    throw 'Member Context cache path is unsafe.'
}

$gateRelativePath = '.ai/context/context-sync-gate.ps1'
if ($config.repository -ceq 'qbit-ai-toolkit') {
    $origin = & git.exe -c core.longpaths=true -C $memberRoot remote get-url origin
    if ($LASTEXITCODE -ne 0 -or $origin -notmatch '^(?:https://github\.com/qbit-hub/qbit-ai-toolkit(?:\.git)?/?|git@github\.com:qbit-hub/qbit-ai-toolkit(?:\.git)?|ssh://git@github\.com/qbit-hub/qbit-ai-toolkit(?:\.git)?/?)$') {
        throw 'Self-managed Toolkit origin does not match the canonical Toolkit repository.'
    }
    $gateRelativePath = 'installers/ai-context/templates/common/member/context-sync-gate.ps1'
}
$gate = Join-Path $memberRoot $gateRelativePath
$trustedGate = Join-Path $hostPath 'templates/member/context-sync-gate.ps1'
$trustedText = Read-GateText $trustedGate
$memberText = Read-GateText $gate
if (-not $trustedText -or -not $memberText -or
    -not [string]::Equals($memberText, $trustedText, [StringComparison]::Ordinal)) {
    throw 'Member strict sync gate differs from the trusted host template.'
}

$runtime = Join-Path $codexPath '.runtime'
$marker = Join-Path $runtime 'active-member.json'
$runtimeItem = Get-SafeItem $runtime -Optional
$existingMarker = Get-SafeItem $marker -Optional
if (($runtimeItem -and -not $runtimeItem.PSIsContainer) -or ($existingMarker -and $existingMarker.PSIsContainer)) {
    throw 'Host runtime directory or active-member marker has the wrong type.'
}
if (-not $PSCmdlet.ShouldProcess($marker, "Validate and select '$memberRoot'")) {
    return
}

# Use the same Windows engine and Start contract as the host's SessionStart hook.
$engine = Join-Path $env:SystemRoot 'System32/WindowsPowerShell/v1.0/powershell.exe'
& $engine -NoProfile -ExecutionPolicy Bypass -File $gate -MemberPath $memberRoot -Mode Start
if ($LASTEXITCODE -ne 0) {
    throw "Member strict Context Start failed (exit $LASTEXITCODE)."
}

$null = Get-SafeItem $runtime -Optional
[IO.Directory]::CreateDirectory($runtime) | Out-Null
$existingMarker = Get-SafeItem $marker -Optional
if ($existingMarker) {
    if ($existingMarker.PSIsContainer) {
        throw 'Host active-member marker must be a file.'
    }
    $selection = $null
    try {
        $selection = Get-Content -LiteralPath $marker -Raw -Encoding UTF8 | ConvertFrom-Json
    } catch {
        # A regular file with invalid JSON can be repaired by a valid selection.
        if ($_.FullyQualifiedErrorId -notmatch '^(?:InvalidJson|System.ArgumentException)') { throw }
    }
    if ($selection -and $selection.PSObject.Properties['path'] -and $selection.path -is [string] -and
        $selection.path.Replace('/', '\').TrimEnd('\') -ieq $memberRoot.TrimEnd('\')) {
        Write-Host "Active member already selected: $memberRoot"
        return
    }
}

# Stage on the same filesystem and publish in one operation.
$temporaryMarker = Join-Path $runtime ('.active-member-' + [Guid]::NewGuid().ToString('N') + '.tmp')
try {
    $json = @{ path = $memberRoot } | ConvertTo-Json
    [IO.File]::WriteAllText($temporaryMarker, $json + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
    if ($existingMarker) {
        [IO.File]::Replace($temporaryMarker, $marker, [NullString]::Value)
    } else {
        [IO.File]::Move($temporaryMarker, $marker)
    }
} finally {
    [IO.File]::Delete($temporaryMarker)
}

Write-Host "Active member selected: $memberRoot. Start a new Codex session to use it."

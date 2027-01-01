#requires -Version 5.1
param(
    [Parameter(Mandatory = $true)]
    [string]$Target
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'templates/common/member/context-transfer.ps1')

function Invoke-Git {
    param([string]$WorkingDirectory, [string[]]$Arguments)

    $output = & git -c core.longpaths=true -C $WorkingDirectory @Arguments
    if ($LASTEXITCODE -ne 0) { throw 'Unable to inspect Git state for offline recovery.' }
    return [pscustomobject]@{ Output = ($output -join "`n").Trim() }
}

$root = [IO.Path]::GetFullPath($Target)
$gitRoot = (Invoke-Git -WorkingDirectory $root -Arguments @('rev-parse','--show-toplevel')).Output
if ([IO.Path]::GetFullPath($gitRoot) -ne $root) { throw 'Offline recovery requires the exact member worktree root.' }

foreach ($relative in @('.', '.ai', '.ai/context', '.ai/context/config.json', '.ai-bridge',
                        '.ai-bridge/context-offline.json', '.ai-bridge/context-checkpoint.json',
                        '.ai-bridge/context-checkpoint-pending.json')) {
    $item = Get-Item -LiteralPath (Join-Path $root $relative) -Force
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'Offline recovery paths must not traverse a reparse point.' }
}

$configPath = Join-Path $root '.ai/context/config.json'
$config = Read-ContextJson -Path $configPath -Label 'AI context configuration'
$pending = Read-ContextJson -Path (Join-Path $root '.ai-bridge/context-checkpoint-pending.json') -Label 'Pending checkpoint journal'
if ([int]$config.schemaVersion -ne 1 -or [string]$pending.phase -cnotin @('prepared','committed')) {
    throw 'Offline recovery requires a supported member configuration and an existing prepared or committed checkpoint.'
}

$cacheRelative = [string]$config.context.cachePath
if ([string]::IsNullOrWhiteSpace($cacheRelative) -or [IO.Path]::IsPathRooted($cacheRelative) -or
    $cacheRelative -match '(^|[/\\])\.\.($|[/\\])') { throw 'Offline recovery cache must be inside the member worktree.' }
$cache = $root
foreach ($segment in $cacheRelative -split '[/\\]') {
    if ([string]::IsNullOrWhiteSpace($segment) -or $segment -eq '.') { continue }
    $cache = Join-Path $cache $segment
    $item = Get-Item -LiteralPath $cache -Force
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'Offline recovery cache must not traverse a reparse point.' }
}
if ($cache -eq $root) { throw 'Offline recovery requires a separate context cache.' }

$branch = [string]$config.context.branch
$configuredRemote = [string]$config.context.remote
$remote = if ($configuredRemote -match '^[A-Za-z][A-Za-z0-9+.-]*://') {
    $configuredRemote.TrimEnd('/')
} else {
    [IO.Path]::GetFullPath([IO.Path]::Combine($root,$configuredRemote)).TrimEnd([char[]]@('\','/'))
}
$marker = Get-ContextOfflineMarker -RepoRoot $root -CachePath $cache -Config $config -Branch $branch -Remote $remote
if ($null -eq $marker -or [int]$marker.schemaVersion -ne 2) { throw 'Offline recovery requires a verified schema 2 import.' }

$engine = Join-Path $PSScriptRoot 'templates/common/central/tooling/context-lifecycle.ps1'
& $engine -Action checkpoint -RepositoryRoot $root -ConfigPath $configPath -Offline -ReplayOnly
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Update-ContextOfflineMarkerHead -RepoRoot $root -CachePath $cache -Config $config -Branch $branch -Remote $remote -Marker $marker

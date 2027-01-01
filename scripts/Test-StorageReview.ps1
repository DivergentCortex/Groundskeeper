# Read-only integration check. Pass absolute files or directories to find in a fresh assessment.
[CmdletBinding()]
param([Parameter(Mandatory, ValueFromRemainingArguments)][string[]]$Target)

$ErrorActionPreference = 'Stop'
$run = [IO.Directory]::CreateTempSubdirectory('groundskeeper-review-').FullName
$priorLog = $env:KEEPER_LOG_PATH
try {
    $env:KEEPER_LOG_PATH = Join-Path $run 'review.log'
    Import-Module (Join-Path (Split-Path $PSScriptRoot) 'DivergentCortex.Groundskeeper.psd1') -Force
    $findings = @(Get-Groundskeeper -HistoryPath (Join-Path $run 'history.json') |
        Where-Object { $_.RecordType -eq 'StorageFinding' -and $_.Group -eq 'Investigate' })
    $missing = 0
    foreach ($path in $Target) {
        $matchesForPath = @($findings | Where-Object {
            $_.Path -eq $path -or $_.Path.StartsWith($path + [IO.Path]::DirectorySeparatorChar, [StringComparison]::Ordinal)
        })
        if (!$matchesForPath.Count) { $missing++; Write-Warning "Missing finding for $path" }
        $matchesForPath | Select-Object Path, Group, Status, SizeBytes, What | ConvertTo-Json -Compress
    }
    if ($missing) { Write-Error "$missing expected storage findings absent. Log at $env:KEEPER_LOG_PATH" }
} finally {
    $env:KEEPER_LOG_PATH = $priorLog
}

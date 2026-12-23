#Requires -Version 5.1
<#
.SYNOPSIS
    Demonstrates assessment, preview and apply against a disposable cache.
#>
[CmdletBinding(DefaultParameterSetName = 'Fixture')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Assessment')]
    [switch]$AssessInstalled,

    [Parameter(Mandatory, ParameterSetName = 'Preview')]
    [switch]$PreviewInstalled
)

$moduleRoot = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $moduleRoot 'Modules/DivergentCortex.Witness/DivergentCortex.Witness.psd1') -DisableNameChecking -ErrorAction Stop
. (Join-Path $moduleRoot 'Private/Get-WindowsErrorCode.ps1')

if ($AssessInstalled -or $PreviewInstalled) {
    Import-Module (Join-Path $moduleRoot 'Groundskeeper.psd1') -ErrorAction Stop
    if ($AssessInstalled) { Get-Groundskeeper -Plugins -Cache -Storage -Clutter }
    else {
        Invoke-Groundskeeper -Plugins |
            Select-Object Mode, Success, ExitCode, PluginProposedCount, PluginUpdatedCount |
            Format-Table -AutoSize
    }
    return
}

$fixtureRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('groundskeeper-workflow-' + [guid]::NewGuid().ToString('N'))
$pluginRoot = Join-Path $fixtureRoot 'cache/example/tools'
$cacheRoot = Join-Path $fixtureRoot 'cache'
$rulesPath = Join-Path $fixtureRoot 'rules.psd1'
$logPath = Join-Path $fixtureRoot 'workflow.log'
Initialize-Log -LogFilePath $logPath -ScriptName 'Show-GroundskeeperWorkflow'

$exitCode = 0
foreach ($name in '1.0.0', '2.0.0') {
    $path = Join-Path $pluginRoot "$name/plugin.json"
    try {
        Write-Log "Attempting FixtureDirectoryCreate for '$path'" -Severity Info
        $null = [System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($path))
        Write-Log "FixtureDirectoryCreate succeeded for '$path'" -Severity Success
    }
    catch {
        Write-Log "FixtureDirectoryCreate failed for '$path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        $exitCode = 1
        break
    }

    try {
        Write-Log "Attempting FixtureManifestWrite on '$path'" -Severity Info
        [System.IO.File]::WriteAllText($path, ('{"name":"tools","version":"' + $name + '"}'))
        Write-Log "FixtureManifestWrite succeeded on '$path'" -Severity Success
    }
    catch {
        Write-Log "FixtureManifestWrite failed on '$path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        $exitCode = 1
        break
    }
}

if ($exitCode -eq 0) {
    $escapedCache = $cacheRoot.Replace("'", "''")
    $escapedRoot = $fixtureRoot.Replace("'", "''")
    $rules = @"
@{
    Providers = @{}
    Rules = @(
        @{ Name = 'ExampleCache'; Type = 'VersionedCache'; Root = '$escapedCache'; Marketplaces = @('example'); Plugins = @('tools'); KeepNewest = 1; QuietMinutes = 0 }
        @{ Name = 'ExampleStorage'; Type = 'DiskThreshold'; Path = '$escapedRoot'; MinFree = '1' }
    )
}
"@
    try {
        Write-Log "Attempting FixtureRulesWrite on '$rulesPath'" -Severity Info
        [System.IO.File]::WriteAllText($rulesPath, $rules)
        Write-Log "FixtureRulesWrite succeeded on '$rulesPath'" -Severity Success
    }
    catch {
        Write-Log "FixtureRulesWrite failed on '$rulesPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        $exitCode = 1
    }
}

if ($exitCode -eq 0) {
    $manifestPath = Join-Path $moduleRoot 'Groundskeeper.psd1'
    try {
        Write-Log "Attempting ModuleImport on '$manifestPath'" -Severity Info
        Import-Module $manifestPath -ErrorAction Stop
        Write-Log "ModuleImport succeeded on '$manifestPath'" -Severity Success
    }
    catch {
        Write-Log "ModuleImport failed on '$manifestPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        $exitCode = 1
    }
}

if ($exitCode -eq 0) {
    $PSDefaultParameterValues = @{ 'Get-Groundskeeper:ConfigPath' = $rulesPath; 'Invoke-Groundskeeper:ConfigPath' = $rulesPath }
    $assessment = @(Get-Groundskeeper -Plugins -Cache -Storage -Clutter)
    $assessment | Select-Object Section, Rule, Metric, Value, Unit, Status | Format-Table -AutoSize

    $preview = Invoke-Groundskeeper -Cache
    $preview | Select-Object Mode, Success, CacheCandidateCount, CacheRemovedCount, CacheFreedBytes | Format-Table -AutoSize
    if (-not $preview.Success -or $preview.CacheCandidateCount -ne 1) {
        Write-Log 'Fixture preview did not identify exactly one removal candidate.' -Severity Error
        $exitCode = 1
    }
    else {
        $applied = Invoke-Groundskeeper -Cache -Apply -Confirm:$false
        $applied | Select-Object Mode, Success, CacheCandidateCount, CacheRemovedCount, CacheFreedBytes | Format-Table -AutoSize
        if (-not $applied.Success -or $applied.CacheRemovedCount -ne 1 -or
            (Test-Path -LiteralPath (Join-Path $pluginRoot '1.0.0')) -or
            -not (Test-Path -LiteralPath (Join-Path $pluginRoot '2.0.0'))) {
            Write-Log 'Fixture apply did not remove only the old version.' -Severity Error
            $exitCode = 1
        }
    }
}

exit $exitCode

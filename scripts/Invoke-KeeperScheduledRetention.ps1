#Requires -Version 5.1
<#
.SYNOPSIS
    Previews scheduled cache retention and optionally applies maintenance.
.PARAMETER Remove
    Apply the cache retention rules. The default is preview.
.PARAMETER UpdatePlugins
    Apply plugin updates separately from cache maintenance.
.PARAMETER NoPluginMaintenance
    Retained for existing schedules. Cannot be combined with UpdatePlugins.
.PARAMETER ConfigPath
    Rules file to use. Defaults to Config/CacheRetentionRules.psd1.
#>
[CmdletBinding()]
param(
    [switch]$Remove,
    [switch]$NoPluginMaintenance,
    [switch]$UpdatePlugins,

    [ValidateNotNullOrEmpty()]
    [string]$ConfigPath
)

$moduleRoot = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $moduleRoot '_modules/ps/DivergentCortex.Witness/DivergentCortex.Witness.psd1') -DisableNameChecking -ErrorAction Stop
. (Join-Path $moduleRoot 'Private/Get-WindowsErrorCode.ps1')

$exitCode = 0
$retentionLog = Join-Path $moduleRoot "logs/keeper.cache.retention_$(Get-Date -Format yyyyMMdd).log"
$env:KEEPER_LOG_PATH = $retentionLog
Initialize-Log -LogFilePath $retentionLog -ScriptName 'Invoke-KeeperScheduledRetention'

$manifestPath = Join-Path $moduleRoot 'Groundskeeper.psd1'
try {
    Write-Log "Attempting ModuleImport on '$manifestPath'" -Severity Info
    Import-Module $manifestPath -Force -ErrorAction Stop
    Write-Log "ModuleImport succeeded on '$manifestPath'" -Severity Success
}
catch {
    Write-Log "ModuleImport failed on '$manifestPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
    $exitCode = [Math]::Max(1, (Get-WindowsErrorCode -Exception $_))
}

if ($exitCode -eq 0 -and $NoPluginMaintenance -and $UpdatePlugins) {
    Write-Log 'NoPluginMaintenance and UpdatePlugins cannot be combined.' -Severity Error
    $exitCode = 87
}
elseif ($exitCode -eq 0) {
    $maintenanceParameters = @{ Confirm = $false }
    if ($ConfigPath) { $maintenanceParameters.ConfigPath = $ConfigPath }

    $cacheResult = Invoke-Groundskeeper @maintenanceParameters -Cache -Apply:$Remove
    $exitCode = [int]$cacheResult.ExitCode

    if ($UpdatePlugins) {
        $pluginResult = Invoke-Groundskeeper @maintenanceParameters -Plugins -Apply
        $exitCode = [Math]::Max($exitCode, [int]$pluginResult.ExitCode)
    }
}

Finalize-Log -Message "Invoke-KeeperScheduledRetention finished. Exit code: $exitCode" -Severity $(if ($exitCode -eq 0) { 'Success' } else { 'Warning' })
exit $exitCode

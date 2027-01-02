# =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
# -  Created on:    04/23/2023                                      -
# =  Author:        Curtis Leggett                                  =
# -  Copyright:     2026 Divergent Cortex                           -
# =  Organization:  Divergent Cortex                                =
# -  Version:       2026.11.30.067                                  -
# =-=-                       =-=-=-=-=-=-=-=                     -=-=
# -       The witness is a ghost,                                   -
# =                      yet, somewhere,                            =
# -                             a file is remembering you.          -
# =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=

Set-StrictMode -Version Latest

# 5.1 has no IsWindows so absence means windows
$script:WitnessIsWindows = if (Test-Path Variable:IsWindows) { $IsWindows } else { $true }

$script:WitnessLogFilePath = $null
$script:WitnessCleanupRan = $false
$script:WitnessBannerDefault = Join-Path $PSScriptRoot 'config/banner.psd1'
$script:WitnessRedactionReporting = $false
$script:WitnessSecretValueRegex = $null

# consumers override these with global variables
$script:WitnessAutoCleanup = $true
$script:WitnessMaxSizeMB = 10
$script:WitnessMaxAgeDays = 7
$script:WitnessVerboseConsole = $false
$script:WitnessVerboseLogfile = $false
$script:WitnessDebugConsole = $false
$script:WitnessDebugLogfile = $false

# private helpers load first in dependency order
$privatePath = Join-Path $PSScriptRoot 'Private'
. (Join-Path $privatePath 'Get-PlatformContext.ps1')
. (Join-Path $privatePath 'Get-BannerConfig.ps1')
. (Join-Path $privatePath 'Clear-LogFile.ps1')
. (Join-Path $privatePath 'Resolve-WitnessLogPath.ps1')
. (Join-Path $privatePath 'ConvertTo-WitnessRedactedText.ps1')
. (Join-Path $privatePath 'Write-WitnessFailureLine.ps1')
. (Join-Path $privatePath 'Get-WitnessContextUser.ps1')
. (Join-Path $privatePath 'New-WitnessLogDirectory.ps1')
. (Join-Path $privatePath 'Write-WitnessConsoleLine.ps1')
. (Join-Path $privatePath 'Invoke-WitnessRotation.ps1')
. (Join-Path $privatePath 'Add-WitnessLogLine.ps1')
. (Join-Path $privatePath 'Invoke-WitnessAutoCleanup.ps1')
. (Join-Path $privatePath 'Restore-WitnessLocation.ps1')
. (Join-Path $privatePath 'Write-WitnessBannerFile.ps1')

$publicPath = Join-Path $PSScriptRoot 'Public'
. (Join-Path $publicPath 'Write-Log.ps1')
. (Join-Path $publicPath 'Initialize-Log.ps1')
. (Join-Path $publicPath 'Finalize-Log.ps1')

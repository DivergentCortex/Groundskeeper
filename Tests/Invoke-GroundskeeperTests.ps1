[CmdletBinding()]
param(
    [switch]$PublicCommands
)

$exitCode = 0
$testPath = if ($PublicCommands) { Join-Path $PSScriptRoot 'Groundskeeper.Module.Tests.ps1' } else { $PSScriptRoot }
$testResult = Invoke-Pester -Path $testPath -Output Detailed -PassThru
if ($null -eq $testResult -or $testResult.Result -ne 'Passed' -or $testResult.TotalCount -eq 0) {
    $exitCode = 1
}
exit $exitCode

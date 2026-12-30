<#
.SYNOPSIS
    Runs the Groundskeeper Pester tests and sets the exit code.
.DESCRIPTION
    Exits 0 when every test passed and 1 when any test failed or none ran. Needs Pester 5.
.PARAMETER PublicCommands
    Run only the tests for module load, exports and help.
.EXAMPLE
    pwsh -File ./Tests/Invoke-GroundskeeperTests.ps1
#>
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

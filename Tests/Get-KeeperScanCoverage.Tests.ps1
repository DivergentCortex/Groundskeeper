

#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the accounted-for line that compares a scan with the space the drives report as used.

.DESCRIPTION
    Builds scan-shaped objects and proves the percent, the unaccounted bytes and the sentence: a scan that
    covers the used space names no holders, one that falls short names the unreadable places and the
    usual overhead, and the record carries the type names the table view reads.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Get-KeeperScanCoverage.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module DivergentCortex.Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'DivergentCortex.Groundskeeper.psd1') -Force -ErrorAction Stop
}

Describe 'Get-KeeperScanCoverage' {
    It 'reports a scan that covers the used space with no holders' {
        $record = InModuleScope DivergentCortex.Groundskeeper {
            $scan = [pscustomobject]@{ TotalBytes = [long]990; UnreadableCount = 0; Unreadable = @() }
            Get-KeeperScanCoverage -Scan $scan -UsedBytes 1000
        }
        $record.AccountedPercent | Should -Be 99
        $record.UnaccountedBytes | Should -Be 10
        @($record.Holder).Count | Should -Be 0
        $record.Why | Should -Not -BeLike '*can be held by*'
    }

    It 'names the unreadable places and the usual overhead when the scan falls short' {
        $record = InModuleScope DivergentCortex.Groundskeeper {
            $unreadable = @(
                [pscustomobject]@{ Path = '/private/area'; Operation = 'DirectoryList' }
                [pscustomobject]@{ Path = '/other/deeper/area'; Operation = 'DirectoryList' }
            )
            $scan = [pscustomobject]@{ TotalBytes = [long]5000000000; UnreadableCount = 2; Unreadable = $unreadable }
            Get-KeeperScanCoverage -Scan $scan -UsedBytes 8000000000
        }
        $record.AccountedPercent | Should -Be 62.5
        $record.UnaccountedBytes | Should -Be 3000000000
        $record.Why | Should -BeLike '*can be held by*'
        $record.Why | Should -BeLike '*/private/area*'
        $record.Why | Should -BeLike '*file system overhead*'
    }

    It 'carries the type names the table view reads' {
        $record = InModuleScope DivergentCortex.Groundskeeper {
            $scan = [pscustomobject]@{ TotalBytes = [long]1; UnreadableCount = 0; Unreadable = @() }
            Get-KeeperScanCoverage -Scan $scan -UsedBytes 2
        }
        $record.PSObject.TypeNames | Should -Contain 'Groundskeeper.ScanCoverage'
        $record.PSObject.TypeNames | Should -Contain 'Groundskeeper.StorageRow'
        $record.RecordType | Should -Be 'ScanCoverage'
    }
}

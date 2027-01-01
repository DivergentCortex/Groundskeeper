

#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the saved scan history and the growth rows built from it.

.DESCRIPTION
    Uses files inside the test drive only. Proves that a test run refuses a history file outside
    the test drive, that snapshots round trip and are cut to the newest five, that a missing file is an
    empty history and a broken one is reported, that only places which gained at least 1 MiB are
    reported fastest first, and that Get-Groundskeeper reports a place that grew between two scans.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Get-KeeperScanHistory.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module DivergentCortex.Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'DivergentCortex.Groundskeeper.psd1') -Force -ErrorAction Stop
}

Describe 'Resolve-KeeperHistoryPath' {
    It 'accepts a file inside the test drive' {
        $file = Join-Path $TestDrive 'state/scans.json'
        $outcome = InModuleScope DivergentCortex.Groundskeeper -Parameters @{ File = $file } { Resolve-KeeperHistoryPath -HistoryPath $File }
        $outcome.Success | Should -BeTrue
        $outcome.Path | Should -Be ([System.IO.Path]::GetFullPath($file))
    }

    It 'refuses a file outside the test drive' {
        $outcome = InModuleScope DivergentCortex.Groundskeeper { Resolve-KeeperHistoryPath -HistoryPath ([System.IO.Path]::Combine([System.IO.Path]::GetPathRoot($HOME), 'nowhere', 'scans.json')) }
        $outcome.Success | Should -BeFalse
        $outcome.Reason | Should -Be 'TestBoundary'
    }

    It 'refuses the default file during a test run' {
        $outcome = InModuleScope DivergentCortex.Groundskeeper { Resolve-KeeperHistoryPath }
        $outcome.Success | Should -BeFalse
        $outcome.Reason | Should -Be 'TestBoundary'
    }
}

Describe 'Save-KeeperScanHistory and Get-KeeperScanHistory' {
    It 'treats a missing file as an empty history' {
        $file = Join-Path $TestDrive 'none/scans.json'
        $read = InModuleScope DivergentCortex.Groundskeeper -Parameters @{ File = $file } { Get-KeeperScanHistory -Path $File }
        $read.Success | Should -BeTrue
        @($read.Snapshot).Count | Should -Be 0
    }

    It 'reports a file that is not valid JSON' {
        $file = Join-Path $TestDrive 'broken.json'
        [System.IO.File]::WriteAllText($file, '{ not json')
        $read = InModuleScope DivergentCortex.Groundskeeper -Parameters @{ File = $file } { Get-KeeperScanHistory -Path $File }
        $read.Success | Should -BeFalse
        $read.Reason | Should -Be 'HistoryUnreadable'
    }

    It 'keeps only the newest five snapshots and the largest places' {
        $file = Join-Path $TestDrive 'roll/scans.json'
        $count = InModuleScope DivergentCortex.Groundskeeper -Parameters @{ File = $file } {
            for ($run = 1; $run -le 7; $run++) {
                $past = Get-KeeperScanHistory -Path $File
                $finding = @(
                    [pscustomobject]@{ Id = 'a'; Name = 'Alpha'; SizeBytes = [long]($run * 1000) }
                    [pscustomobject]@{ Id = 'b'; Name = 'Beta'; SizeBytes = [long]50 }
                    [pscustomobject]@{ Id = 'c'; Name = 'Gamma'; SizeBytes = [long]5000 }
                )
                $null = Save-KeeperScanHistory -Path $File -Snapshot $past.Snapshot -Finding $finding -UsedBytes 9000 -ScannedBytes 8000 -PlaceLimit 2
            }
            Get-KeeperScanHistory -Path $File
        }
        @($count.Snapshot).Count | Should -Be 5
        @($count.Snapshot[-1].Place).Count | Should -Be 2
        $count.Snapshot[-1].Place[0].Id | Should -Be 'a'
        $count.Snapshot[-1].Place[0].SizeBytes | Should -Be 7000
        $count.Snapshot[-1].UsedBytes | Should -Be 9000
    }
}

Describe 'Get-KeeperGrowth' {
    BeforeAll {
        $script:Mebibyte = [long]1048576
    }

    It 'returns nothing without a saved snapshot' {
        $growth = InModuleScope DivergentCortex.Groundskeeper { @(Get-KeeperGrowth -Finding @([pscustomobject]@{ Id = 'a'; Name = 'Alpha'; SizeBytes = [long]1 }) -Snapshot @()) }
        $growth.Count | Should -Be 0
    }

    It 'reports only places that gained at least 1 MiB, fastest first, with change percent and days' {
        $growth = InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Mebibyte = $script:Mebibyte } {
            $ticks = [datetime]::UtcNow.AddDays(-2).Ticks
            $place = @(
                [pscustomobject]@{ Id = 'a'; Name = 'Alpha'; SizeBytes = 100 * $Mebibyte }
                [pscustomobject]@{ Id = 'b'; Name = 'Beta'; SizeBytes = 100 * $Mebibyte }
                [pscustomobject]@{ Id = 'c'; Name = 'Gamma'; SizeBytes = 100 * $Mebibyte }
                [pscustomobject]@{ Id = 'd'; Name = 'Delta'; SizeBytes = 100 * $Mebibyte }
            )
            $snapshot = @([pscustomobject]@{ Ticks = $ticks; UsedBytes = [long]0; ScannedBytes = [long]0; Place = $place })
            $finding = @(
                [pscustomobject]@{ Id = 'a'; Name = 'Alpha'; SizeBytes = 200 * $Mebibyte; AgeDays = 1 }
                [pscustomobject]@{ Id = 'b'; Name = 'Beta'; SizeBytes = 400 * $Mebibyte; AgeDays = 2 }
                [pscustomobject]@{ Id = 'c'; Name = 'Gamma'; SizeBytes = 100 * $Mebibyte + 1000; AgeDays = 3 }
                [pscustomobject]@{ Id = 'd'; Name = 'Delta'; SizeBytes = 50 * $Mebibyte; AgeDays = 4 }
                [pscustomobject]@{ Id = 'e'; Name = 'Epsilon'; SizeBytes = 900 * $Mebibyte; AgeDays = 5 }
            )
            @(Get-KeeperGrowth -Finding $finding -Snapshot $snapshot)
        }
        $growth.Count | Should -Be 2
        $growth[0].Name | Should -Be 'Beta'
        $growth[0].ChangeBytes | Should -Be (300 * $script:Mebibyte)
        $growth[0].ChangePercent | Should -Be 300
        $growth[0].Days | Should -Be 2
        $growth[1].Name | Should -Be 'Alpha'
        $growth[1].ChangePercent | Should -Be 100
        $growth[0].PSObject.TypeNames | Should -Contain 'Groundskeeper.Growth'
        $growth[0].PSObject.TypeNames | Should -Contain 'Groundskeeper.StorageRow'
        $growth[0].Group | Should -Be 'Growing'
    }
}

Describe 'Get-Groundskeeper history' {
    It 'names a place that grew between two scans and saves each scan' {
        $file = Join-Path $TestDrive 'public/scans.json'
        $size = [long](100 * 1048576)
        $first = InModuleScope DivergentCortex.Groundskeeper -Parameters @{ File = $file; Size = $size } {
            Mock Get-KeeperStorageFinding {
                [pscustomobject]@{
                    Reason = ''; UsedBytes = [long]1000; Scan = [pscustomobject]@{ TotalBytes = [long]900; UnreadableCount = 0; Unreadable = @() }
                    Finding = @([pscustomobject]@{ RecordType = 'StorageFinding'; Group = 'Investigate'; Id = 'x'; Name = 'Xray'; SizeBytes = $Size; AgeDays = 1 })
                }
            }
            Mock Get-KeeperStorageTotal { }
            Mock Get-KeeperDriveSpace { [pscustomobject]@{ Drive = @() } }
            @(Get-Groundskeeper -HistoryPath $File | Where-Object { $_.RecordType -eq 'Growth' })
        }
        $first.Count | Should -Be 0
        Test-Path -LiteralPath $file | Should -BeTrue
        $second = InModuleScope DivergentCortex.Groundskeeper -Parameters @{ File = $file; Size = $size } {
            Mock Get-KeeperStorageFinding {
                [pscustomobject]@{
                    Reason = ''; UsedBytes = [long]1000; Scan = [pscustomobject]@{ TotalBytes = [long]900; UnreadableCount = 0; Unreadable = @() }
                    Finding = @([pscustomobject]@{ RecordType = 'StorageFinding'; Group = 'Investigate'; Id = 'x'; Name = 'Xray'; SizeBytes = $Size * 3; AgeDays = 1 })
                }
            }
            Mock Get-KeeperStorageTotal { }
            Mock Get-KeeperDriveSpace { [pscustomobject]@{ Drive = @() } }
            @(Get-Groundskeeper -HistoryPath $File | Where-Object { $_.RecordType -eq 'Growth' })
        }
        $second.Count | Should -Be 1
        $second[0].Name | Should -Be 'Xray'
        $second[0].ChangePercent | Should -Be 200
        $read = InModuleScope DivergentCortex.Groundskeeper -Parameters @{ File = $file } { Get-KeeperScanHistory -Path $File }
        @($read.Snapshot).Count | Should -Be 2
    }
}

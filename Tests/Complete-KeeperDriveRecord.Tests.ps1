#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the plain text and short tables of the drive commands.
.EXAMPLE
    Invoke-Pester -Path ./Tests/Complete-KeeperDriveRecord.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:Root = Split-Path $PSScriptRoot
    Import-Module (Join-Path $script:Root 'DivergentCortex.Groundskeeper.psd1') -Force -ErrorAction Stop
}

Describe 'Drive record text' {
    It 'has a sentence for every reason the drive code can set' {
        $folders = 'Private/DriveTesting', 'Public' | ForEach-Object { Join-Path $script:Root $_ }
        $code = Get-ChildItem -LiteralPath $folders -Filter '*Drive*.ps1' -File -Recurse | Get-Content -Raw
        $reason = [regex]::Matches(($code -join "`n"), "(?:record|Record|answer)\.Reason = '([A-Za-z ]+)'|-Reason ([A-Z]\w+)") |
            ForEach-Object { "$($_.Groups[1].Value)$($_.Groups[2].Value)" } | Sort-Object -Unique
        $reason.Count | Should -BeGreaterThan 20
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Reason = $reason } {
            param($Reason)
            # the surface scan writes these two itself
            $missing = $Reason | Where-Object { $_ -notin 'ConnectionUnstable', 'VolumeNotEmpty' -and (Get-KeeperReasonText -Reason $_ -Target 'X') -like '*did not finish (*' }
            $missing | Should -BeNullOrEmpty
        }
    }

    It 'keeps every property and shows words instead of the code' {
        $record = InModuleScope DivergentCortex.Groundskeeper { New-KeeperDriveHealthRecord -Device '/dev/fixture' -Source smartctl -CheckedAt (Get-Date) }
        $record.Reason = 'SmartQueryIncomplete'
        Mock Get-KeeperDriveHealth -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{ Success = $true; Drive = @($record) } }.GetNewClosure()
        $result = Get-GroundskeeperDriveHealth
        $result.Reason | Should -Be SmartQueryIncomplete
        $result.PSObject.Properties.Name | Should -Contain PendingSectors
        $screen = $result | Out-String -Width 200
        $screen | Should -Match 'What it means'
        $screen | Should -Match 'answered only part of the health check'
        $screen | Should -Not -Match 'SmartQueryIncomplete'
    }

    It 'returns the same properties from every drive test' {
        $file = Join-Path $TestDrive 'sample.bin'
        [IO.File]::WriteAllBytes($file, [byte[]](1..200))
        $read = Test-GroundskeeperDrive -Path $file
        $write = Test-GroundskeeperDrive -Path $TestDrive -WriteVerify -SizeMB 1 -Confirm:$false
        $preview = Test-GroundskeeperDrive -Path '/dev/fixture' -SurfaceScan -WhatIf
        $names = $read.PSObject.Properties.Name -join ','
        $write.PSObject.Properties.Name -join ',' | Should -Be $names
        $preview.PSObject.Properties.Name -join ',' | Should -Be $names
        $read, $write, $preview | Out-String -Width 200 | Should -Match 'Repeat read[\s\S]*Small write[\s\S]*Surface scan'
    }
}

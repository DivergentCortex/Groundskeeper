#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for reading a smartctl response into a drive health record.
.EXAMPLE
    Invoke-Pester -Path ./Tests/Update-KeeperSmartRecord.Tests.ps1 -Output Detailed
#>

BeforeAll {
    Remove-Module DivergentCortex.Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'DivergentCortex.Groundskeeper.psd1') -Force -ErrorAction Stop

    function Read-Smart {
        param([string]$Json)
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Json = $Json } {
            param($Json)
            $record = New-KeeperDriveHealthRecord -Device '/dev/sdz' -Source smartctl -CheckedAt (Get-Date)
            Update-KeeperSmartRecord -Record $record -Response ([pscustomobject]@{ ExitCode = 0; TimedOut = $false; StandardOutput = $Json; Reason = $null })
            $record
        }
    }
}

Describe 'Update-KeeperSmartRecord' {
    It 'leaves a value the drive did not report empty instead of zero' {
        $record = Read-Smart -Json '{ "model_name": "Test", "smart_status": { "passed": true } }'
        $record.HealthStatus | Should -Be 'Healthy'
        $record.TemperatureC | Should -BeNullOrEmpty
        $record.PowerOnHours | Should -BeNullOrEmpty
        $record.PowerCycleCount | Should -BeNullOrEmpty
        $record.WearPercent | Should -BeNullOrEmpty
        $record.SizeBytes | Should -BeNullOrEmpty
    }

    It 'keeps a real zero' {
        $record = Read-Smart -Json '{ "smart_status": { "passed": true }, "nvme_smart_health_information_log": { "percentage_used": 0, "temperature": 41 } }'
        $record.WearPercent | Should -BeExactly 0
        $record.TemperatureC | Should -BeExactly 41
    }

    It 'keeps the health verdict when one value has the wrong type' {
        $record = Read-Smart -Json '{ "smart_status": { "passed": true }, "power_cycle_count": "many", "power_on_time": { "hours": 12 } }'
        $record.HealthStatus | Should -Be 'Healthy'
        $record.PowerCycleCount | Should -BeNullOrEmpty
        $record.PowerOnHours | Should -BeExactly 12
    }

    It 'reports a response it cannot parse' {
        $record = Read-Smart -Json '{ "model_name": '
        $record.HealthStatus | Should -Be 'Unknown'
        $record.Reason | Should -Be 'SmartDataUnparseable'
    }
}

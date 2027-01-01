#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the public drive health and stability commands.
.DESCRIPTION
    Confirms repeat-read verification, explicit write-test gating, cleanup, and unknown health values.
.EXAMPLE
    Invoke-Pester -Path ./Tests/Test-GroundskeeperDrive.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module DivergentCortex.Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'DivergentCortex.Groundskeeper.psd1') -Force -ErrorAction Stop
}

Describe 'Test-GroundskeeperDrive' {
    It 'reads the selected file repeatedly and reports matching hashes' {
        $path = Join-Path $TestDrive 'read-fixture.bin'
        $contents = [byte[]](0..255)
        [System.IO.File]::WriteAllBytes($path, $contents)

        $result = @(Test-GroundskeeperDrive -Path $path -Passes 2)

        $result.Count | Should -Be 1
        $result[0].RecordType | Should -Be 'DriveTest'
        $result[0].TestMode | Should -Be 'Read'
        $result[0].Status | Should -Be 'Passed'
        $result[0].PassCount | Should -Be 2
        $result[0].BytesRead | Should -Be ($contents.Length * 2)
        $result[0].Stable | Should -BeTrue
        $result[0].ExpectedHash | Should -Be $result[0].ObservedHash
    }

    It 'refuses an empty sample and a single pass' {
        $path = Join-Path $TestDrive 'empty.bin'
        [System.IO.File]::WriteAllBytes($path, [byte[]]::new(0))
        $result = Test-GroundskeeperDrive -Path $path
        $result.Reason | Should -Be 'EmptyFile'
        $result.Stable | Should -BeFalse
        { Test-GroundskeeperDrive -Path $path -Passes 1 } | Should -Throw
    }

    It 'resolves relative paths from the PowerShell location' {
        [System.IO.File]::WriteAllText((Join-Path $TestDrive 'sample.txt'), 'abc')
        Push-Location $TestDrive
        try {
            $result = Test-GroundskeeperDrive -Path './sample.txt' -Passes 3
            $result.BytesRead | Should -Be 9
            $result.Success | Should -BeTrue
        }
        finally { Pop-Location }
    }

    It 'refuses special devices without reading them' -Skip:(-not $IsLinux) {
        $result = Test-GroundskeeperDrive -Path '/dev/null'
        $result.Reason | Should -Be 'NotRegularFile'
        $result.BytesRead | Should -Be 0
    }

    It 'rejects a changed sample length before claiming stability' {
        $path = Join-Path $TestDrive 'growing.bin'
        [System.IO.File]::WriteAllText($path, 'abcd')
        Mock Get-Item -ModuleName DivergentCortex.Groundskeeper -ParameterFilter { $LiteralPath -like '*growing.bin' } {
            [pscustomobject]@{ Length = 3; Attributes = 0; UnixStat = @{ ItemType = 'File' } }
        }
        $result = Test-GroundskeeperDrive -Path $path
        $result.Reason | Should -Be 'FileSizeChangedDuringRead'
        $result.Stable | Should -BeFalse
        $result.Success | Should -BeFalse
    }

    It 'protects existing files on the target volume' {
        $folder = [System.IO.Directory]::CreateDirectory((Join-Path $TestDrive 'preservation')).FullName
        $path = Join-Path $folder '.groundskeeper-drive-test-existing.bin'
        [System.IO.File]::WriteAllText($path, 'keep this')
        $result = Test-GroundskeeperDrive -Path $folder -WriteVerify -SizeMB 2 -Confirm:$false
        $result.Success | Should -BeTrue
        [System.IO.File]::ReadAllText($path) | Should -BeExactly 'keep this'
        $result.TemporaryFilePath | Should -Not -Be $path
        $result.TemporaryFileRemoved | Should -BeTrue
    }

    It 'refuses a volume below the reserve without creating a file' {
        Mock Get-KeeperDriveTestSpace -ModuleName DivergentCortex.Groundskeeper { @{Success = $true; FreeBytes = 256MB} }
        $result = Test-GroundskeeperDrive -Path $TestDrive -WriteVerify -SizeMB 1 -Confirm:$false
        $result.Reason | Should -Be 'InsufficientFreeSpace'
        $result.TemporaryFilePath | Should -BeNullOrEmpty
    }

    It 'never borrows space from the parent filesystem' {
        Mock Get-KeeperDriveTestSpace -ModuleName DivergentCortex.Groundskeeper { @{Success = $false; FreeBytes = $null} }
        Mock Get-KeeperDriveSpace -ModuleName DivergentCortex.Groundskeeper {}
        $result = Test-GroundskeeperDrive -Path $TestDrive -WriteVerify -SizeMB 1 -Confirm:$false
        Should -Invoke Get-KeeperDriveSpace -ModuleName DivergentCortex.Groundskeeper -Times 0 -Exactly
        $result.Reason | Should -Be 'DriveSpaceUnknown'
        $result.BytesWritten | Should -Be 0
    }

    It 'does not write when the explicit write test is only previewed' {
        $result = Test-GroundskeeperDrive -Path $TestDrive -WriteVerify -SizeMB 1 -WhatIf

        $result.Status | Should -Be 'NotRun'
        $result.Reason | Should -Be 'WhatIf'
        $result.TemporaryFilePath | Should -BeNullOrEmpty
        @(Get-ChildItem -LiteralPath $TestDrive -Force -Filter '.groundskeeper-drive-test-*' -File).Count | Should -Be 0
    }

    It 'writes, verifies, and removes only its new temporary file when opted in' {
        $result = Test-GroundskeeperDrive -Path $TestDrive -WriteVerify -SizeMB 1 -Confirm:$false

        $result.Status | Should -Be 'Passed'
        $result.Success | Should -BeTrue
        $result.BytesWritten | Should -Be 1048576
        $result.BytesRead | Should -Be 1048576
        $result.ExpectedHash | Should -Be $result.ObservedHash
        $result.TemporaryFileRemoved | Should -BeTrue
        Test-Path -LiteralPath $result.TemporaryFilePath | Should -BeFalse
    }
}

Describe 'Get-GroundskeeperDriveHealth' {
    It 'keeps query errors and SMART history separate from current failure' {
        InModuleScope DivergentCortex.Groundskeeper {
            $data = @{ smart_status = @{ passed = $true } }
            (Get-KeeperSmartAssessment -Data $data -ExitCode 0).HealthStatus | Should -Be Healthy
            (Get-KeeperSmartAssessment -Data $data -ExitCode 2).HealthStatus | Should -Be Unknown
            (Get-KeeperSmartAssessment -Data $data -ExitCode 8).HealthStatus | Should -Be Unhealthy
            (Get-KeeperSmartAssessment -Data $data -ExitCode 64).HealthStatus | Should -Be Warning
            (Get-KeeperSmartAssessment -Data @{} -ExitCode 0).HealthStatus | Should -Be Unknown
            $data.smart_status.passed = $false
            (Get-KeeperSmartAssessment -Data $data -ExitCode 0).HealthStatus | Should -Be Unhealthy
        }
    }

    It 'reports NVMe and ATA media problems even with a passing summary' {
        InModuleScope DivergentCortex.Groundskeeper {
            $data = @{ smart_status = @{ passed = $true }; nvme_smart_health_information_log = @{ media_errors = 2 } }
            $nvme = Get-KeeperSmartAssessment -Data $data -ExitCode 0
            $nvme.HealthStatus | Should -Be Warning
            $nvme.MediaErrors | Should -Be 2
            $nvme.PendingSectors | Should -BeNullOrEmpty
            $data.Remove('nvme_smart_health_information_log')
            $data.ata_smart_attributes = @{ table = @(@{ name = 'Current_Pending_Sector'; raw = @{ value = 3 } }) }
            $ata = Get-KeeperSmartAssessment -Data $data -ExitCode 0
            $ata.HealthStatus | Should -Be Warning
            $ata.PendingSectors | Should -Be 3
        }
    }

    It 'does not infer disk health from Win32 inventory OK' {
        $inventory = InModuleScope DivergentCortex.Groundskeeper {
            $wasWindows = $IsWindows
            try {
                Set-Variable -Name IsWindows -Value $true -Scope Script
                function Get-PhysicalDisk { @() }
                function Get-CimInstance {
                    [pscustomobject]@{ DeviceID = 'fixture'; Status = 'OK'; InterfaceType = 'USB' }
                }
                Get-KeeperDriveHealth
            }
            finally {
                Set-Variable -Name IsWindows -Value $wasWindows -Scope Script
            }
        }
        $inventory.Drive[0].Source | Should -Be Win32DiskDrive
        $inventory.Drive[0].HealthStatus | Should -Be Unknown
        $inventory.Drive[0].Reason | Should -Be InventoryOnly
    }

    It 'reports Unknown when Windows inventory has no health status' {
        $inventory = InModuleScope DivergentCortex.Groundskeeper {
            $wasWindows = $IsWindows
            $wasLinux = $IsLinux
            try {
                Set-Variable -Name IsWindows -Value $true -Scope Script
                Set-Variable -Name IsLinux -Value $false -Scope Script
                Set-Item -Path Function:\Get-PhysicalDisk -Value {
                    [pscustomobject]@{
                        DeviceId = '0'
                        FriendlyName = 'Test disk'
                        Model = 'Fixture'
                        BusType = 'SATA'
                        Size = 1024
                        HealthStatus = $null
                        OperationalStatus = @('OK')
                    }
                }
                Get-KeeperDriveHealth
            }
            finally {
                Remove-Item -Path Function:\Get-PhysicalDisk -ErrorAction SilentlyContinue
                Set-Variable -Name IsWindows -Value $wasWindows -Scope Script
                Set-Variable -Name IsLinux -Value $wasLinux -Scope Script
            }
        }

        $inventory.Drive[0].HealthStatus | Should -Be 'Unknown'
        $inventory.Drive[0].Source | Should -Be 'WindowsStorage'
    }

    It 'preserves Unknown rather than turning missing drive-health data into Healthy' {
        Mock Get-KeeperDriveHealth -ModuleName DivergentCortex.Groundskeeper {
            [pscustomobject]@{
                Success = $true
                Drive = @([pscustomobject]@{
                    Device = '/dev/example'
                    HealthStatus = 'Unknown'
                    Reason = 'smartctl is not installed'
                })
            }
        }

        $result = @(Get-GroundskeeperDriveHealth)

        $result.Count | Should -Be 1
        $result[0].HealthStatus | Should -Be 'Unknown'
        $result[0].Reason | Should -Be 'smartctl is not installed'
    }
}

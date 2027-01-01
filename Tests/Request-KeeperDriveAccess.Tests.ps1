#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for administrator access during drive checks.
.DESCRIPTION
    Every approval and sudo call is mocked. dd reads disposable TestDrive files and no real disk is opened.
.EXAMPLE
    Invoke-Pester -Path ./Tests/Request-KeeperDriveAccess.Tests.ps1 -Output Detailed
#>

BeforeAll {
    Import-Module (Join-Path (Split-Path $PSScriptRoot) 'DivergentCortex.Groundskeeper.psd1') -Force -ErrorAction Stop
}

Describe 'Administrator approval' {
    BeforeEach {
        Mock Get-KeeperPrivilege -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{ Elevated = $false; Method = 'sudo' } }
        Mock Test-KeeperInteractiveSession -ModuleName DivergentCortex.Groundskeeper { $true }
        Mock Confirm-KeeperSudoAccess -ModuleName DivergentCortex.Groundskeeper { $true }
        Mock Read-Host -ModuleName DivergentCortex.Groundskeeper { 'y' }
    }

    It 'approves only an explicit yes' {
        InModuleScope DivergentCortex.Groundskeeper {
            (Request-KeeperDriveAccess -Operation Surface -Device '/dev/sdz').Success | Should -BeTrue
            Should -Invoke Confirm-KeeperSudoAccess -Times 1 -Exactly
        }
    }

    It 'treats <Answer> as a no and never starts sudo' -ForEach @(@{ Answer = '' }, @{ Answer = 'n' }, @{ Answer = 'sure' }) {
        Mock Read-Host -ModuleName DivergentCortex.Groundskeeper { $Answer }.GetNewClosure()
        InModuleScope DivergentCortex.Groundskeeper {
            $result = Request-KeeperDriveAccess -Operation Surface -Device '/dev/sdz'
            $result.Success | Should -BeFalse
            $result.Reason | Should -Be ElevationDeclined
            $result.Message | Should -Match 'was not read.*nothing about the drive'
            Should -Invoke Confirm-KeeperSudoAccess -Times 0 -Exactly
        }
    }

    It 'reports a wrong password as a sign-in problem' {
        Mock Confirm-KeeperSudoAccess -ModuleName DivergentCortex.Groundskeeper { $false }
        InModuleScope DivergentCortex.Groundskeeper {
            $result = Request-KeeperDriveAccess -Operation SMART -Device '/dev/sdz'
            $result.Reason | Should -Be ElevationFailed
            $result.Message | Should -Match 'Check your password'
        }
    }

    It 'never asks without a terminal, under WhatIf or when already an administrator' {
        InModuleScope DivergentCortex.Groundskeeper {
            Mock Test-KeeperInteractiveSession { $false }
            (Request-KeeperDriveAccess -Operation Surface -Device '/dev/sdz').Reason | Should -Be ElevationUnavailable
            Mock Test-KeeperInteractiveSession { $true }
            & { $WhatIfPreference = $true; (Request-KeeperDriveAccess -Operation Surface -Device '/dev/sdz').Reason } | Should -Be ElevationUnavailable
            Mock Get-KeeperPrivilege { [pscustomobject]@{ Elevated = $true; Method = 'sudo' } }
            (Request-KeeperDriveAccess -Operation Surface -Device '/dev/sdz').Reason | Should -Be AdministratorDenied
            Should -Invoke Read-Host -Times 0 -Exactly
        }
    }

    It 'names every drive in one question' {
        Mock Write-Log -ModuleName DivergentCortex.Groundskeeper {}
        InModuleScope DivergentCortex.Groundskeeper {
            $null = Request-KeeperDriveAccess -Operation SMART -Device '/dev/sdy', '/dev/sdz'
            Should -Invoke Read-Host -Times 1 -Exactly
            Should -Invoke Write-Log -Times 1 -Exactly -ParameterFilter { $WriteBackToHost -and $Message -like '*/dev/sdy, /dev/sdz*only reads*' }
        }
    }
}

Describe 'Linux administrator reads' -Skip:(-not $IsLinux) {
    BeforeEach {
        Mock Get-KeeperSurfaceTarget -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{ Success = $true; Path = $Path; SizeBytes = 4096 } }
        Mock Request-KeeperDriveAccess -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{ Success = $true; Reason = $null; Message = $null } }
        Mock Read-KeeperDiskStream -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{ Success = $true; Reason = $null; Message = $null; BytesRead = 4096L } }
        Mock Invoke-KeeperNativeCommand -ModuleName DivergentCortex.Groundskeeper {}
    }

    It 'refuses <Device> before asking for access' -ForEach @(
        @{ Device = '/dev/sda1' }, @{ Device = '/dev/sda;id' }, @{ Device = "/dev/sda`n" }, @{ Device = '/dev/../etc/shadow' }, @{ Device = '-v' }
    ) {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Device = $Device } {
            param($Device)
            (Invoke-KeeperLinuxDiskRead -Device $Device -Operation Surface -SizeBytes 4096).Reason | Should -Be InvalidSurfaceTarget
            Should -Invoke Request-KeeperDriveAccess -Times 0 -Exactly
            Should -Invoke Read-KeeperDiskStream -Times 0 -Exactly
        }
    }

    It 'refuses a disk whose size changed' {
        InModuleScope DivergentCortex.Groundskeeper {
            (Invoke-KeeperLinuxDiskRead -Device '/dev/sdz' -Operation Surface -SizeBytes 8192).Success | Should -BeFalse
            Should -Invoke Read-KeeperDiskStream -Times 0 -Exactly
        }
    }

    It 'starts only the disk reader through sudo' {
        InModuleScope DivergentCortex.Groundskeeper {
            (Invoke-KeeperLinuxDiskRead -Device '/dev/sdz' -Operation Surface -SizeBytes 4096).BytesRead | Should -Be 4096
            Should -Invoke Read-KeeperDiskStream -Times 1 -Exactly -ParameterFilter { ($Launcher -join ' ') -eq '/usr/bin/sudo --' -and $Path -eq '/dev/sdz' }
        }
    }

    It 'asks once for several disks and leaves out a path that is not a disk' {
        Mock Read-KeeperDiskStream -ModuleName DivergentCortex.Groundskeeper { foreach ($item in $Path) { [pscustomobject]@{ Success = $true; Reason = $null; Message = $null; BytesRead = 4096L; DurationMilliseconds = 1L } } }
        InModuleScope DivergentCortex.Groundskeeper {
            $result = @(Invoke-KeeperLinuxDiskRead -Device '/dev/sdy', '/dev/sda1', '/dev/sdz' -Operation Surface -SizeBytes 4096, 4096, 4096)
            $result.Success | Should -Be @($true, $false, $true)
            Should -Invoke Request-KeeperDriveAccess -Times 1 -Exactly -ParameterFilter { ($Device -join ' ') -eq '/dev/sdy /dev/sdz' }
            Should -Invoke Read-KeeperDiskStream -Times 1 -Exactly -ParameterFilter { ($Path -join ' ') -eq '/dev/sdy /dev/sdz' }
        }
    }

    It 'does not start a reader after a no' {
        InModuleScope DivergentCortex.Groundskeeper {
            Mock Request-KeeperDriveAccess { [pscustomobject]@{ Success = $false; Reason = 'ElevationDeclined'; Message = 'No thanks' } }
            $result = Invoke-KeeperLinuxDiskRead -Device '/dev/sdz' -Operation Surface -SizeBytes 4096
            $result.Reason | Should -Be ElevationDeclined
            $result.Message | Should -Be 'No thanks'
            Should -Invoke Read-KeeperDiskStream -Times 0 -Exactly
        }
    }
}

Describe 'Disk reader progress and failures' -Skip:(-not $IsLinux) {
    BeforeAll {
        $script:Sample = Join-Path $TestDrive 'sample.img'
        [IO.File]::WriteAllBytes($script:Sample, [byte[]]::new(3MB + 512))
    }

    It 'counts every byte with the installed dd' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ File = $script:Sample } {
            param($File)
            $result = Read-KeeperDiskStream -Path $File -SizeBytes (3MB + 512)
            $result.Reason | Should -BeNullOrEmpty
            $result.Success | Should -BeTrue
            $result.BytesRead | Should -Be (3MB + 512)
        }
    }

    It 'fails when the source ends early' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ File = $script:Sample } {
            param($File)
            $result = Read-KeeperDiskStream -Path $File -SizeBytes 8MB
            $result.Success | Should -BeFalse
            $result.Reason | Should -Be UnexpectedEndOfDevice
            $result.BytesRead | Should -Be (3MB + 512)
        }
    }

    It 'reads two disks at the same time and keeps their results apart' {
        InModuleScope DivergentCortex.Groundskeeper {
            Mock Write-Log {}
            $script = 'case "$2" in if=one) sleep 1; printf "8 bytes copied\n" >&2;; *) sleep 1; printf "dd: error reading two: Input/output error\n4 bytes copied\n" >&2; exit 1;; esac'
            $clock = [System.Diagnostics.Stopwatch]::StartNew()
            $result = @(Read-KeeperDiskStream -Path 'one', 'two' -SizeBytes 8, 8 -Launcher '/bin/sh', '-c', $script, 'sh')
            $clock.Elapsed.TotalSeconds | Should -BeLessThan 1.9
            $result[0].Success | Should -BeTrue
            $result[0].BytesRead | Should -Be 8
            $result[1].Reason | Should -Be SurfaceReadFailed
            $result[1].BytesRead | Should -Be 4
        }
    }

    It 'reports a missing source as an open failure' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ File = "$($script:Sample).missing" } {
            param($File)
            $result = Read-KeeperDiskStream -Path $File -SizeBytes 8MB
            $result.Reason | Should -Be SurfaceOpenFailed
            $result.BytesRead | Should -Be 0
        }
    }

    It 'shows live progress and separates <Name>' -ForEach @(
        @{ Name = 'a disk read error'; Reason = 'SurfaceReadFailed'; Bytes = 1048576
            Script = 'printf "\r1048576 bytes (1.0 MB, 1.0 MiB) copied, 1 s, 1.0 MB/s\ndd: error reading disk: Input/output error\n1+0 records in\n1+0 records out\n1048576 bytes (1.0 MB, 1.0 MiB) copied, 1 s, 1.0 MB/s\n" >&2; exit 1' }
        @{ Name = 'an interrupted scan'; Reason = 'ReaderStopped'; Bytes = 1048576
            Script = 'printf "1048576 bytes (1.0 MB, 1.0 MiB) copied, 1 s, 1.0 MB/s\n" >&2; exit 130' }
        @{ Name = 'a sudo refusal'; Reason = 'ElevationFailed'; Bytes = 0
            Script = 'printf "sudo: 3 incorrect password attempts\n" >&2; exit 1' }
    ) {
        Mock Write-Progress -ModuleName DivergentCortex.Groundskeeper {}
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Script = $Script; Reason = $Reason; Bytes = $Bytes } {
            param($Script, $Reason, $Bytes)
            $result = Read-KeeperDiskStream -Path 'fixture' -SizeBytes 4MB -Launcher '/bin/sh', '-c', $Script
            $result.Reason | Should -Be $Reason
            $result.BytesRead | Should -Be $Bytes
            $result.Message | Should -Not -BeNullOrEmpty
            if ($Bytes) {
                Should -Invoke Write-Progress -ParameterFilter { $PercentComplete -eq 25 -and $SecondsRemaining -ge 0 }
            }
        }
    }
}

Describe 'Surface scan after access is denied' -Skip:(-not $IsLinux) {
    BeforeEach {
        # a folder opened as a file raises the same access error as a protected disk
        $script:Denied = $TestDrive.FullName ?? "$TestDrive"
        Mock Get-KeeperSurfaceTarget -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{ Success = $true; Path = $Path; SizeBytes = 4096 } }
    }

    It 'keeps <Reason> out of the drive results' -ForEach @(
        @{ Reason = 'ElevationDeclined' }, @{ Reason = 'ElevationFailed' }, @{ Reason = 'ElevationUnavailable' }, @{ Reason = 'ReaderStopped' }
    ) {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Path = $script:Denied; Expected = $Reason } {
            param($Path, $Expected)
            Mock Invoke-KeeperLinuxDiskRead { [pscustomobject]@{ Success = $false; Reason = $Expected; Message = 'plain text'; BytesRead = 0L } }
            $result = Test-KeeperDriveSurface -Path $Path
            $result.Status | Should -Be NotRun
            $result.Reason | Should -Be $Expected
            $result.AccessDenied | Should -BeTrue
            $result.Message | Should -Be 'plain text'
            $result.FailedRangeStart | Should -BeNullOrEmpty
        }
    }

    It 'passes a complete administrator read' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Path = $script:Denied } {
            param($Path)
            Mock Invoke-KeeperLinuxDiskRead { [pscustomobject]@{ Success = $true; Reason = $null; Message = $null; BytesRead = 4096L } }
            $result = Test-KeeperDriveSurface -Path $Path
            $result.Status | Should -Be Passed
            $result.AccessDenied | Should -BeFalse
            $result.BytesRead | Should -Be 4096
        }
    }

    It 'fails a scan at byte zero when the disk itself reports an error' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Path = $script:Denied } {
            param($Path)
            Mock Invoke-KeeperLinuxDiskRead { [pscustomobject]@{ Success = $false; Reason = 'SurfaceReadFailed'; Message = 'read error'; BytesRead = 0L } }
            $result = Test-KeeperDriveSurface -Path $Path
            $result.Status | Should -Be Failed
            $result.FailedRangeStart | Should -Be 0
            $result.FailedRangeBytes | Should -Be 4096
        }
    }
}

Describe 'Health report after access is denied' {
    BeforeAll {
        $script:DeniedJson = '{"smartctl":{"exit_status":2,"messages":[{"string":"Smartctl open device: /dev/sdz failed: Permission denied","severity":"error"}]},"device":{"name":"/dev/sdz"}}'
        $script:HealthyJson = '{"device":{"name":"/dev/sdz"},"model_name":"Fixture","smart_status":{"passed":true},"temperature":{"current":31},"power_on_time":{"hours":12}}'
    }

    It 'separates denied access from another open failure' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Denied = $script:DeniedJson } {
            param($Denied)
            (Get-KeeperSmartAssessment -Data (ConvertFrom-Json $Denied) -ExitCode 2).Reason | Should -Be SmartAccessDenied
            $other = [pscustomobject]@{ smartctl = @{ messages = @(@{ string = 'No such device' }) } }
            (Get-KeeperSmartAssessment -Data $other -ExitCode 2).Reason | Should -Be SmartOpenFailed
        }
    }

    It 'asks once, then fills the same record from the administrator read' -Skip:(-not $IsLinux) {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Denied = $script:DeniedJson; Healthy = $script:HealthyJson } {
            param($Denied, $Healthy)
            Mock Get-Command { [pscustomobject]@{ Source = '/usr/sbin/smartctl' } } -ParameterFilter { $Name -eq 'smartctl' }
            Mock Invoke-KeeperNativeCommand { [pscustomobject]@{ ExitCode = 2; StandardOutput = $Denied; TimedOut = $false; Reason = 'NativeCommandFailed' } }
            Mock Request-KeeperDriveAccess { [pscustomobject]@{ Success = $true; Reason = $null; Message = $null } }
            Mock Invoke-KeeperLinuxDiskRead {
                [pscustomobject]@{ Success = $true; Reason = $null; Message = $null; Response = [pscustomobject]@{ ExitCode = 0; StandardOutput = $Healthy; TimedOut = $false; Reason = $null } }
            }
            $queried = @((Get-KeeperDriveHealth).Drive | Where-Object { $null -ne $_.SmartExitCode })
            if (-not $queried.Count) {
                Set-ItResult -Skipped -Because 'this machine exposes no physical disks'
                return
            }
            $queried.HealthStatus | Select-Object -Unique | Should -Be Healthy
            $queried[0].TemperatureC | Should -Be 31
            Should -Invoke Request-KeeperDriveAccess -Times 1 -Exactly
            Should -Invoke Invoke-KeeperLinuxDiskRead -Times $queried.Count -Exactly -ParameterFilter { $Approved }

            Mock Request-KeeperDriveAccess { [pscustomobject]@{ Success = $false; Reason = 'ElevationDeclined'; Message = 'plain text' } }
            $refused = @((Get-KeeperDriveHealth).Drive | Where-Object { $null -ne $_.SmartExitCode })
            $refused.HealthStatus | Select-Object -Unique | Should -Be Unknown
            $refused.Reason | Select-Object -Unique | Should -Be ElevationDeclined
        }
    }

    It 'never asks while listing drives' {
        InModuleScope DivergentCortex.Groundskeeper {
            Mock Request-KeeperDriveAccess {}
            $null = Get-KeeperDriveHealth -InventoryOnly
            Should -Invoke Request-KeeperDriveAccess -Times 0 -Exactly
        }
    }

    It 'adds denied Windows counters without replacing the Windows health status' {
        $record = InModuleScope DivergentCortex.Groundskeeper {
            $wasWindows = $IsWindows
            $wasLinux = $IsLinux
            try {
                Set-Variable -Name IsWindows -Value $true -Scope Script
                Set-Variable -Name IsLinux -Value $false -Scope Script
                function Get-PhysicalDisk { [pscustomobject]@{ DeviceId = '3'; FriendlyName = 'Fixture'; HealthStatus = 'Healthy'; Size = 1024 } }
                function Get-StorageReliabilityCounter {
                    [CmdletBinding()] param($PhysicalDisk)
                    Write-Error -Message 'Access denied' -Category PermissionDenied
                }
                Mock Invoke-KeeperWindowsDiskRead {
                    [pscustomobject]@{ Success = $true; Reason = $null; Message = $null; Data = @([pscustomobject]@{ DeviceId = '3'; Temperature = 40; PowerOnHours = 7; PowerCycleCount = 2; Wear = 1 }) }
                }
                (Get-KeeperDriveHealth).Drive
                Mock Invoke-KeeperWindowsDiskRead { [pscustomobject]@{ Success = $false; Reason = 'ElevationDeclined'; Message = 'plain text'; Data = $null } }
                (Get-KeeperDriveHealth).Drive
            }
            finally {
                Set-Variable -Name IsWindows -Value $wasWindows -Scope Script
                Set-Variable -Name IsLinux -Value $wasLinux -Scope Script
            }
        }
        $record[0].TemperatureC | Should -Be 40
        $record[0].HealthStatus | Should -Be Healthy
        $record[0].Reason | Should -BeNullOrEmpty
        $record[1].Reason | Should -Be ElevationDeclined
        $record[1].HealthStatus | Should -Be Healthy
    }
}

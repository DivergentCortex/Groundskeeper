#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for connection drops during a surface scan.
.DESCRIPTION
    The kernel log is supplied by a mock. No real log or disk is read.
.EXAMPLE
    Invoke-Pester -Path ./Tests/Get-KeeperDiskEvent.Tests.ps1 -Output Detailed
#>

BeforeAll {
    Import-Module (Join-Path (Split-Path $PSScriptRoot) 'DivergentCortex.Groundskeeper.psd1') -Force -ErrorAction Stop
}

Describe 'Get-KeeperDiskEvent' -Skip:(-not $IsLinux) {
    BeforeEach {
        $script:Link = '../devices/pci0000:00/0000:00:14.0/usb2/2-3/2-3.1/2-3.1:1.0/host6/target6:0:0/6:0:0:0/block/sdz'
        $script:Log = @(
            '2026-01-01T10:00:00 kernel: usb 2-3.1: reset SuperSpeed USB device number 4 using xhci_hcd'
            '2026-01-01T10:00:01 kernel: sd 6:0:0:0: [sdz] tag#3 FAILED Result: hostbyte=DID_ERROR'
            '2026-01-01T10:00:02 kernel: I/O error, dev sdz, sector 2048 op 0x0:(READ)'
            '2026-01-01T10:00:03 kernel: usb 2-4: reset SuperSpeed USB device number 5 using xhci_hcd'
            '2026-01-01T10:00:04 kernel: I/O error, dev sdy, sector 2048 op 0x0:(READ)'
            '2026-01-01T10:00:05 kernel: sd 16:0:0:0: [sdy] tag#3 FAILED Result: hostbyte=DID_ERROR'
            '2026-01-01T10:00:06 kernel: EXT4-fs (sdz1): mounted filesystem, opts: errors=remount-ro'
            '2026-01-01T10:00:07 kernel: sd 6:0:0:0: [sdz] Attached SCSI disk'
        ) -join "`n"
    }

    It 'returns only the resets and errors of the scanned disk' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Link = $script:Link; Log = $script:Log } {
            param($Link, $Log)
            Mock Invoke-KeeperNativeCommand { [pscustomobject]@{ Success = $true; StandardOutput = $Log } }
            $result = Get-KeeperDiskEvent -Path '/dev/sdz' -Link $Link -Since ([datetimeoffset]::Now)
            $result.Success | Should -BeTrue
            $result.Count | Should -Be 3
            $result.Event -join ' ' | Should -Not -Match 'sdy|usb 2-4|remount|Attached'
        }
    }

    It 'says the log is unreadable instead of reporting no events' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Link = $script:Link } {
            param($Link)
            Mock Invoke-KeeperNativeCommand { [pscustomobject]@{ Success = $true; StandardOutput = '' } }
            (Get-KeeperDiskEvent -Path '/dev/sdz' -Link $Link -Since ([datetimeoffset]::Now)).Success | Should -BeFalse
            Should -Invoke Invoke-KeeperNativeCommand -Times 1 -Exactly
        }
    }
}

Describe 'Surface scan result and the system log' {
    BeforeEach {
        Mock Get-KeeperSurfaceTarget -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{ Success = $true; Path = $Path; SizeBytes = 4096 } }
        Mock Read-KeeperDisk -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{ Success = $true; Reason = $null; Message = $null; BytesRead = 4096L } }
        Mock Get-KeeperDiskLink -ModuleName DivergentCortex.Groundskeeper {}
    }

    It 'does not pass a complete read when the connection dropped' {
        Mock Get-KeeperDiskEvent -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{ Success = $true; Count = 2; Event = @('reset', 'reset') } }
        $result = Test-GroundskeeperDrive -Path '/dev/fixture' -SurfaceScan -Confirm:$false
        $result.Success | Should -BeFalse
        $result.Reason | Should -Be ConnectionUnstable
        $result.BytesRead | Should -Be 4096
        $result.SystemLogEventCount | Should -Be 2
        $result.Message | Should -Match 'cable or port'
    }

    It 'passes but says so when the log could not be read' {
        Mock Get-KeeperDiskEvent -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{ Success = $false; Count = 0; Event = @() } }
        $result = Test-GroundskeeperDrive -Path '/dev/fixture' -SurfaceScan -Confirm:$false
        $result.Success | Should -BeTrue
        $result.SystemLogRead | Should -BeFalse
        $result.SystemLogEventCount | Should -BeNullOrEmpty
        $result.Message | Should -Match 'cannot be ruled out'
    }
}

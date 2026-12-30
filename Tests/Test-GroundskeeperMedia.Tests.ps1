#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
# All writes use disposable Pester TestDrive files. No real devices are opened.
BeforeAll {
    Import-Module (Join-Path (Split-Path $PSScriptRoot) 'Groundskeeper.psd1') -Force -ErrorAction Stop
}

Describe 'Full surface read' {
    It 'reads every byte, including a final short buffer, without writing' {
        $file = Join-Path $TestDrive 'image.bin'
        [IO.File]::WriteAllBytes($file, [byte[]]::new(1MB + 512))
        $before = (Get-FileHash -LiteralPath $file).Hash
        Mock Get-KeeperSurfaceTarget -ModuleName Groundskeeper {
            [pscustomobject]@{ Path = $Path; SizeBytes = 1MB + 512 }
        }
        $result = Test-GroundskeeperDrive -Path $file -SurfaceScan -Confirm:$false
        $result.Success | Should -BeTrue
        $result.BytesRead | Should -Be (1MB + 512)
        $result.BytesWritten | Should -Be 0
        (Get-FileHash -LiteralPath $file).Hash | Should -BeExactly $before
    }

    It 'reports an incomplete range at the first unread offset' {
        $file = Join-Path $TestDrive 'short.bin'
        [IO.File]::WriteAllBytes($file, [byte[]]::new(512))
        Mock Get-KeeperSurfaceTarget -ModuleName Groundskeeper {
            [pscustomobject]@{ Path = $Path; SizeBytes = 4096 }
        }
        $result = Test-GroundskeeperDrive -Path $file -SurfaceScan -Confirm:$false
        $result.Success | Should -BeFalse
        $result.FailedRangeStart | Should -Be 512
        $result.FailedRangeBytes | Should -Be 3584
    }

    It 'rejects ordinary directories and regular files as physical disks' {
        $result = Test-GroundskeeperDrive -Path $TestDrive -SurfaceScan -Confirm:$false
        $result.Reason | Should -Be InvalidSurfaceTarget
        $result.BytesRead | Should -Be 0
    }
}

Describe 'USB target selection' {
    It 'rejects a different volume at the same path' {
        InModuleScope Groundskeeper {
            Mock Start-Sleep {}
            Mock Get-KeeperCapacityTarget { [pscustomobject]@{Identity = 'other'} }
            { Wait-KeeperCapacityReconnect -Target @{Path = 'fixture'; Identity = 'original'} } | Should -Throw '*different volume*'
        }
    }

    It 'accepts only a single USB volume at the exact mount on Linux' -Skip:(-not $IsLinux) {
        InModuleScope Groundskeeper -Parameters @{Root = $TestDrive} {
            param($Root)
            $size = [IO.DriveInfo]::new($Root).TotalSize
            $part = @{type='part'; size=$size; mountpoints=@($Root); uuid='fixture'; fstype='exfat'; ro=$false}
            $disk = @{name='fixture'; type='disk'; size=$size; tran='usb'; ro=$false; children=@($part)}
            Mock Invoke-KeeperNativeCommand {
                @{Success=$true; StandardOutput=(@{blockdevices=@($disk)} | ConvertTo-Json -Depth 8)}
            }
            (Get-KeeperCapacityTarget -Path $Root).Device | Should -Be '/dev/fixture'
            Get-KeeperCapacityTarget -Path "$Root/child" | Should -BeNullOrEmpty
            $disk.tran = 'sata'
            { Get-KeeperCapacityTarget -Path $Root } | Should -Throw '*Unsafe USB layout*'
            $disk.tran = 'usb'
            $disk.children += @{type='part'}
            { Get-KeeperCapacityTarget -Path $Root } | Should -Throw '*Unsafe USB layout*'
        }
    }
}

Describe 'Counterfeit flash checks' {
    BeforeEach {
        $folder = [IO.Directory]::CreateDirectory((Join-Path $TestDrive ([guid]::NewGuid().ToString('N')))).FullName
        Mock Get-KeeperCapacityTarget -ModuleName Groundskeeper {
            [pscustomobject]@{ Device = 'fixture'; Identity = 'original'; Path = $Path
                DiskBytes = 160MB; VolumeBytes = 160MB; FreeBytes = 160MB }
        }
        Mock Wait-KeeperCapacityReconnect -ModuleName Groundskeeper {}
    }

    It 'never writes to a populated volume, including hidden files' {
        $file = Join-Path $folder '.important'
        [IO.File]::WriteAllText($file, 'keep')
        $result = Test-GroundskeeperDrive -Path $folder -CapacityTest -EmptyDeviceConfirmed -Confirm:$false
        $result.Reason | Should -Be VolumeNotEmpty
        $result.BytesWritten | Should -Be 0
        [IO.File]::ReadAllText($file) | Should -BeExactly 'keep'
    }

    It 'needs separate disposable media acknowledgement even with confirmation suppressed' {
        (Test-GroundskeeperDrive -Path $folder -CapacityTest -Confirm:$false).Reason | Should -Be EmptyDeviceConfirmationRequired
        (Test-GroundskeeperDrive -Path $folder -CapacityTest -WhatIf).Reason | Should -Be WhatIf
        [IO.Directory]::GetFileSystemEntries($folder).Length | Should -Be 0
    }

    It 'writes the entire planned span before verification and leaves only the reserve' {
        $result = Test-GroundskeeperDrive -Path $folder -CapacityTest -EmptyDeviceConfirmed -Confirm:$false
        $result.Reason | Should -BeNullOrEmpty
        $result.VerifiedBytes | Should -Be 144MB
        $result.UnverifiedBytes | Should -Be 16MB
        $result.Success | Should -BeTrue
        $result.TemporaryFileRemoved | Should -BeTrue
        [IO.Directory]::GetFileSystemEntries($folder).Length | Should -Be 0
        Should -Invoke Wait-KeeperCapacityReconnect -ModuleName Groundskeeper -Times 1
    }

    It 'preserves a same-length replacement at the original test path' {
        Mock Wait-KeeperCapacityReconnect -ModuleName Groundskeeper {
            $file = [IO.Directory]::GetFiles($Target.Path)[0]
            [IO.File]::WriteAllText($file, 'keep')
            $stream = [IO.File]::OpenWrite($file)
            try { $stream.SetLength(144MB) } finally { $stream.Dispose() }
        }
        $result = Test-GroundskeeperDrive -Path $folder -CapacityTest -EmptyDeviceConfirmed -Confirm:$false
        $result.Success | Should -BeFalse
        $result.TemporaryFileRemoved | Should -BeFalse
        $file = [IO.Directory]::GetFiles($folder)[0]
        $reader = [IO.File]::OpenText($file)
        try { $reader.Read() | Should -Be ([int][char]'k') } finally { $reader.Dispose() }
    }

    It 'detects an earlier block overwritten by a later block without authenticating the device' {
        Mock Wait-KeeperCapacityReconnect -ModuleName Groundskeeper {
            $file = [IO.Directory]::GetFiles($Target.Path)[0]
            $stream = [IO.File]::Open($file, 'Open', 'ReadWrite')
            try {
                $buffer = [byte[]]::new(4MB)
                $stream.Position = 8MB
                $null = $stream.Read($buffer, 0, $buffer.Length)
                $stream.Position = 4MB
                $stream.Write($buffer, 0, $buffer.Length)
            }
            finally { $stream.Dispose() }
        }
        $result = Test-GroundskeeperDrive -Path $folder -CapacityTest -EmptyDeviceConfirmed -Confirm:$false
        $result.Reason | Should -Be CapacityMismatchOrMediaFailure
        $result.SuspectedFalseCapacity | Should -BeTrue
        $result.MismatchedBlocks | Should -Be 1
        $result.FirstMismatchOffset | Should -Be 4MB
        $result.VerifiedBytes | Should -Be 140MB
        $result.TemporaryFileRemoved | Should -BeTrue
    }
}

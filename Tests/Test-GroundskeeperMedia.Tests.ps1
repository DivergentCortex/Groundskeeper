#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
# All writes use disposable Pester TestDrive files. No real devices are opened.
BeforeAll {
    Import-Module (Join-Path (Split-Path $PSScriptRoot) 'DivergentCortex.Groundskeeper.psd1') -Force -ErrorAction Stop
}

Describe 'Drive helper contracts' {
    It 'persists operation, result and root failure through Witness' {
        $path = Join-Path $TestDrive 'witness-fixture.bin'
        [IO.File]::WriteAllBytes($path, [byte[]]::new(512))
        $log = Join-Path $TestDrive 'keeper.fixture.log'
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{File = $path; Log = $log} {
            param($File, $Log)
            $PSDefaultParameterValues = @{'Write-Log:Logfile' = $Log; 'Write-Log:WriteBackToHost' = $false}
            (Test-GroundskeeperDrive -Path $File).Success | Should -BeTrue
            (Test-GroundskeeperDrive -Path "$File.missing").Success | Should -BeFalse
        }
        $lines = [IO.File]::ReadAllText($log)
        $lines | Should -Match 'Starting Test-GroundskeeperDrive.*witness-fixture'
        $lines | Should -Match 'completed: mode=Read.*bytes_read=1024'
        $lines | Should -Match 'DriveRead refused.*witness-fixture.bin.missing'
    }

    It 'loads one function per file without loose statements or authored exceptions' {
        $folder = Join-Path (Split-Path $PSScriptRoot) 'Private/DriveTesting'
        foreach ($file in Get-ChildItem -LiteralPath $folder -Filter '*.ps1' -File -Recurse) {
            $errors = $tokens = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$errors)
            $errors | Should -BeNullOrEmpty -Because $file.Name
            $ast.EndBlock.Statements.Count | Should -Be 1 -Because $file.Name
            $ast.EndBlock.Statements[0].Name | Should -Be $file.BaseName
            $ast.Find({ param($node) $node -is [System.Management.Automation.Language.ThrowStatementAst] }, $true) | Should -BeNullOrEmpty
            $ast.Find({ param($node) $node -is [System.Management.Automation.Language.CommandAst] -and $node.GetCommandName() -eq 'Write-Log' }, $true) | Should -Not -BeNullOrEmpty
        }
    }
}

Describe 'Read-only drive picker' {
    BeforeEach {
        Mock Get-KeeperDriveHealth -ModuleName DivergentCortex.Groundskeeper {
            $disks = @(
                [pscustomobject]@{ Device = '/dev/fixture1'; Model = 'First'; BusType = 'USB'; SizeBytes = 1GB }
                [pscustomobject]@{ Device = '/dev/fixture2'; Model = 'Second'; BusType = 'USB'; SizeBytes = 2GB }
            )
            @{ Success = $true; Drive = @($disks | Where-Object { -not $DeviceId -or $_.Device -in $DeviceId }) }
        }
        Mock Test-KeeperDriveSurface -ModuleName DivergentCortex.Groundskeeper {
            foreach ($item in $Path) { [pscustomobject]@{ Success = $true; Path = $item; BytesRead = 1GB } }
        }
        Mock Test-KeeperDriveWrite -ModuleName DivergentCortex.Groundskeeper {}
        Mock Test-KeeperDriveCapacity -ModuleName DivergentCortex.Groundskeeper {}
    }
    AfterEach {
        Should -Invoke Test-KeeperDriveWrite -ModuleName DivergentCortex.Groundskeeper -Times 0 -Exactly
        Should -Invoke Test-KeeperDriveCapacity -ModuleName DivergentCortex.Groundskeeper -Times 0 -Exactly
    }
    It 'binds with no path and never requests a file or a write' {
        Mock Read-Host -ModuleName DivergentCortex.Groundskeeper { 'Q' }
        $null = Test-GroundskeeperDrive
        Should -Invoke Get-KeeperDriveHealth -ModuleName DivergentCortex.Groundskeeper -Times 1 -Exactly -ParameterFilter { $InventoryOnly }
        Should -Invoke Test-KeeperDriveSurface -ModuleName DivergentCortex.Groundskeeper -Times 0 -Exactly
    }
    It 'lists devices without further queries' {
        @(Test-GroundskeeperDrive -List).Count | Should -Be 2
        Should -Invoke Get-KeeperDriveHealth -ModuleName DivergentCortex.Groundskeeper -Times 1 -Exactly
    }
    It 'defaults all drives to health only' {
        @(Test-GroundskeeperDrive -All).Count | Should -Be 2
        Should -Invoke Test-KeeperDriveSurface -ModuleName DivergentCortex.Groundskeeper -Times 0 -Exactly
    }
    It 'scans both disks only when explicitly requested' {
        @(Test-GroundskeeperDrive -All -SurfaceScan -Confirm:$false).Path | Should -Be @('/dev/fixture1','/dev/fixture2')
        Should -Invoke Test-KeeperDriveSurface -ModuleName DivergentCortex.Groundskeeper -Times 1 -Exactly -ParameterFilter { $Path.Count -eq 2 }
    }
    It 'previews a batch without opening a disk' {
        Test-GroundskeeperDrive -All -SurfaceScan -WhatIf
        Should -Invoke Test-KeeperDriveSurface -ModuleName DivergentCortex.Groundskeeper -Times 0 -Exactly
    }
    It 'selects just the second disk for health and supports cancellation' {
        InModuleScope DivergentCortex.Groundskeeper {
            $items = (Get-KeeperDriveHealth -InventoryOnly).Drive
            Mock Read-Host { '2' } -ParameterFilter { $Prompt -like 'Choose*' }
            Mock Read-Host { 'h' } -ParameterFilter { $Prompt -like '*report*' }
            $choice = Select-KeeperDriveTest -Drive $items
            $choice.Mode | Should -Be Health
            $choice.Drive.Count | Should -Be 1
            $choice.Drive[0].Device | Should -Be '/dev/fixture2'
            Mock Read-Host { 'Q' } -ParameterFilter { $Prompt -like 'Choose*' }
            (Select-KeeperDriveTest -Drive $items).Success | Should -BeFalse
        }
    }
    It 'explains both choices and retries a typo without starting a scan' {
        InModuleScope DivergentCortex.Groundskeeper {
            $items = (Get-KeeperDriveHealth -InventoryOnly).Drive
            $answers = [System.Collections.Generic.Queue[string]]::new()
            $answers.Enqueue('all')
            $answers.Enqueue('?')
            $answers.Enqueue('surface scan')
            Mock Read-Host { $answers.Dequeue() }
            Mock Write-Host {}
            $choice = Select-KeeperDriveTest -Drive $items
            $choice.Mode | Should -Be SurfaceScan
            $choice.Drive.Count | Should -Be 2
            Should -Invoke Write-Host -ParameterFilter { "$Object" -like '*Start here if you are unsure*' }
            Should -Invoke Write-Host -ParameterFilter { "$Object" -like '*Unknown means*' }
            Should -Invoke Write-Host -ParameterFilter { "$Object" -like '*take hours*stress*' }
            Should -Invoke Read-Host -Times 3 -Exactly
        }
    }
    It 'rejects batch writes in parameter binding' {
        { Test-GroundskeeperDrive -All -Path $TestDrive -CapacityTest } | Should -Throw
        { Test-GroundskeeperDrive -All -Path $TestDrive -WriteVerify } | Should -Throw
    }
}

Describe 'Full surface read' {
    It 'reads every byte, including a final short buffer, without writing' {
        $file = Join-Path $TestDrive 'image.bin'
        [IO.File]::WriteAllBytes($file, [byte[]]::new(1MB + 512))
        $before = (Get-FileHash -LiteralPath $file).Hash
        Mock Get-KeeperSurfaceTarget -ModuleName DivergentCortex.Groundskeeper {
            [pscustomobject]@{ Success = $true; Path = $Path; SizeBytes = 1MB + 512 }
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
        Mock Get-KeeperSurfaceTarget -ModuleName DivergentCortex.Groundskeeper {
            [pscustomobject]@{ Success = $true; Path = $Path; SizeBytes = 4096 }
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
    It 'does not count inventory failure as ejection' {
        InModuleScope DivergentCortex.Groundskeeper {
            Mock Start-Sleep {}
            Mock Get-KeeperCapacityTarget { @{Success = $false; Reason = 'InventoryFailed'} }
            (Wait-KeeperCapacityReconnect -Target @{Path = 'fixture'; Identity = 'original'}).Reason | Should -Be MountQueryFailed
            Should -Invoke Get-KeeperCapacityTarget -Times 1 -Exactly
        }
    }

    It 'rejects a different volume at the same path' {
        InModuleScope DivergentCortex.Groundskeeper {
            Mock Start-Sleep {}
            Mock Get-KeeperCapacityTarget { [pscustomobject]@{Success = $true; Identity = 'other'} }
            (Wait-KeeperCapacityReconnect -Target @{Path = 'fixture'; Identity = 'original'}).Reason | Should -Be VolumeChanged
        }
    }

    It 'accepts only a single USB volume at the exact mount on Linux' -Skip:(-not $IsLinux) {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{Root = $TestDrive} {
            param($Root)
            $size = [IO.DriveInfo]::new($Root).TotalSize
            $part = @{type='part'; size=$size; mountpoints=@($Root); uuid='fixture'; fstype='exfat'; ro=$false}
            $disk = @{name='fixture'; type='disk'; size=$size; tran='usb'; ro=$false; children=@($part)}
            Mock Invoke-KeeperNativeCommand {
                @{Success=$true; StandardOutput=(@{blockdevices=@($disk)} | ConvertTo-Json -Depth 8)}
            }
            (Get-KeeperCapacityTarget -Path $Root).Device | Should -Be '/dev/fixture'
            (Get-KeeperCapacityTarget -Path "$Root/child").Reason | Should -Be MountAbsent
            $disk.tran = 'sata'
            (Get-KeeperCapacityTarget -Path $Root).Reason | Should -Be 'Unsafe USB layout'
            $disk.tran = 'usb'
            $disk.children += @{type='part'}
            (Get-KeeperCapacityTarget -Path $Root).Reason | Should -Be 'Unsafe USB layout'
        }
    }
}

Describe 'Counterfeit flash checks' {
    BeforeEach {
        $folder = [IO.Directory]::CreateDirectory((Join-Path $TestDrive ([guid]::NewGuid().ToString('N')))).FullName
        Mock Get-KeeperCapacityTarget -ModuleName DivergentCortex.Groundskeeper {
            [pscustomobject]@{ Success = $true; Device = 'fixture'; Identity = 'original'; Path = $Path
                DiskBytes = 160MB; VolumeBytes = 160MB; FreeBytes = 160MB }
        }
        Mock Wait-KeeperCapacityReconnect -ModuleName DivergentCortex.Groundskeeper { @{Success = $true} }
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
        Should -Invoke Wait-KeeperCapacityReconnect -ModuleName DivergentCortex.Groundskeeper -Times 1
    }

    It 'stops before readback when the original volume cannot be verified' {
        Mock Wait-KeeperCapacityReconnect -ModuleName DivergentCortex.Groundskeeper { @{Success = $false; Reason = 'VolumeChanged'} }
        $result = Test-GroundskeeperDrive -Path $folder -CapacityTest -EmptyDeviceConfirmed -Confirm:$false
        $result.Reason | Should -Be ReconnectNotVerified
        $result.BytesRead | Should -Be 0
        $result.Success | Should -BeFalse
        $result.TemporaryFileRemoved | Should -BeTrue
        $result.Message | Should -Not -Match 'may still be on the drive'
    }

    It 'says that test files remain when the drive never comes back' {
        $state = @{ Gone = $false }
        Mock Get-KeeperCapacityTarget -ModuleName DivergentCortex.Groundskeeper {
            if ($state.Gone) { return [pscustomobject]@{ Success = $false; Reason = 'MountAbsent'; Identity = $null } }
            [pscustomobject]@{ Success = $true; Device = 'fixture'; Identity = 'original'; Path = $Path
                DiskBytes = 160MB; VolumeBytes = 160MB; FreeBytes = 160MB }
        }
        Mock Wait-KeeperCapacityReconnect -ModuleName DivergentCortex.Groundskeeper {
            $state.Gone = $true
            @{Success = $false; Reason = 'ReconnectTimeout'}
        }
        $result = Test-GroundskeeperDrive -Path $folder -CapacityTest -EmptyDeviceConfirmed -Confirm:$false
        $result.Reason | Should -Be ReconnectNotVerified
        $result.TemporaryFileRemoved | Should -BeFalse
        $result.Message | Should -Match "did not come back.*may still be on the drive.*$([regex]::Escape($result.TestFilePrefix))"
    }

    It 'explains <Reason> without showing the code' -ForEach @(
        @{ Reason = 'MountAbsent' }, @{ Reason = 'InventoryFailed' }, @{ Reason = 'DriveSpaceUnknown' }
    ) {
        Mock Get-KeeperCapacityTarget -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{ Success = $false; Reason = $Reason; Identity = $null } }
        $result = Test-GroundskeeperDrive -Path $folder -CapacityTest -EmptyDeviceConfirmed -Confirm:$false
        $result.Reason | Should -Be UnsafeCapacityTarget
        $result.Message | Should -Match 'Nothing was written'
        $result.Message | Should -Not -Match $Reason
    }

    It 'preserves a same-length replacement at the original test path' {
        Mock Wait-KeeperCapacityReconnect -ModuleName DivergentCortex.Groundskeeper {
            $file = [IO.Directory]::GetFiles($Target.Path)[0]
            [IO.File]::WriteAllText($file, 'keep')
            $stream = [IO.File]::OpenWrite($file)
            try { $stream.SetLength(144MB) } finally { $stream.Dispose() }
            @{Success = $true}
        }
        $result = Test-GroundskeeperDrive -Path $folder -CapacityTest -EmptyDeviceConfirmed -Confirm:$false
        $result.Success | Should -BeFalse
        $result.TemporaryFileRemoved | Should -BeFalse
        $file = [IO.Directory]::GetFiles($folder)[0]
        $reader = [IO.File]::OpenText($file)
        try { $reader.Read() | Should -Be ([int][char]'k') } finally { $reader.Dispose() }
    }

    It 'detects an earlier block overwritten by a later block without authenticating the device' {
        Mock Wait-KeeperCapacityReconnect -ModuleName DivergentCortex.Groundskeeper {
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
            @{Success = $true}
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

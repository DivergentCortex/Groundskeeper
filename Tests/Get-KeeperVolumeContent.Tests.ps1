#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the empty-drive check and for test file cleanup.
.DESCRIPTION
    Uses folders in TestDrive in place of a drive.
.EXAMPLE
    Invoke-Pester -Path ./Tests/Get-KeeperVolumeContent.Tests.ps1 -Output Detailed
#>

BeforeAll {
    Import-Module (Join-Path (Split-Path $PSScriptRoot) 'DivergentCortex.Groundskeeper.psd1') -Force -ErrorAction Stop
}

Describe 'Empty drive check' -Skip:(-not $IsLinux) {
    BeforeEach {
        $script:Volume = [IO.Directory]::CreateDirectory((Join-Path $TestDrive ([guid]::NewGuid().ToString('N')))).FullName
        $script:Recovery = Join-Path $script:Volume 'lost+found'
        Mock Get-KeeperCapacityTarget -ModuleName DivergentCortex.Groundskeeper {
            [pscustomobject]@{ Success = $true; Device = 'fixture'; Identity = 'original'; Path = $Path
                DiskBytes = 160MB; VolumeBytes = 160MB; FreeBytes = 160MB }
        }
        Mock Wait-KeeperCapacityReconnect -ModuleName DivergentCortex.Groundskeeper { @{ Success = $true } }
    }

    It 'runs the whole capacity test beside an empty lost+found and leaves the folder' {
        $null = [IO.Directory]::CreateDirectory($script:Recovery)
        $result = Test-GroundskeeperDrive -Path $script:Volume -CapacityTest -EmptyDeviceConfirmed -Confirm:$false
        $result.Success | Should -BeTrue
        [IO.Directory]::GetFileSystemEntries($script:Volume) | Should -Be $script:Recovery
    }

    It 'refuses lost+found when it is <Name>' -ForEach @(
        @{ Name = 'a folder with something in it'; Make = { param($p) $null = [IO.Directory]::CreateDirectory($p); [IO.File]::WriteAllText("$p/#12", 'x') } }
        @{ Name = 'a file'; Make = { param($p) [IO.File]::WriteAllText($p, 'x') } }
        @{ Name = 'a link to an empty folder'; Make = { param($p) $t = [IO.Directory]::CreateDirectory("$TestDrive/target").FullName; $null = [IO.Directory]::CreateSymbolicLink($p, $t) } }
    ) {
        & $Make $script:Recovery
        $result = Test-GroundskeeperDrive -Path $script:Volume -CapacityTest -EmptyDeviceConfirmed -Confirm:$false
        $result.Reason | Should -Be VolumeNotEmpty
        $result.BytesWritten | Should -Be 0
        $result.Message | Should -Match 'lost\+found'
    }

    It 'says so when lost+found cannot be read' -Skip:([Environment]::UserName -eq 'root') {
        $null = [IO.Directory]::CreateDirectory($script:Recovery)
        [IO.File]::SetUnixFileMode($script:Recovery, [IO.UnixFileMode]::None)
        $result = Test-GroundskeeperDrive -Path $script:Volume -CapacityTest -EmptyDeviceConfirmed -Confirm:$false
        [IO.File]::SetUnixFileMode($script:Recovery, [IO.UnixFileMode]'UserRead, UserWrite, UserExecute')
        $result.Reason | Should -Be LostFoundUnreadable
        $result.BytesWritten | Should -Be 0
        $result.Message | Should -Match 'sudo ls -A'
    }
}

Describe 'Write test read back and cleanup' {
    It 'says a pass may come from memory when the filesystem refuses a direct read' {
        InModuleScope DivergentCortex.Groundskeeper {
            Mock Read-KeeperDriveTestFile { [pscustomobject]@{ Success = $false; Reason = 'DirectReadUnsupported'; BytesRead = 0L; Hash = $null } } -ParameterFilter { $Direct }
            Mock Read-KeeperDriveTestFile {
                [pscustomobject]@{ Success = $true; Reason = $null; BytesRead = $SizeBytes; Hash = (Get-FileHash -LiteralPath $Path).Hash }
            } -ParameterFilter { -not $Direct }
        }
        $result = Test-GroundskeeperDrive -Path $TestDrive -WriteVerify -SizeMB 1 -Confirm:$false
        $result.Success | Should -BeTrue
        $result.CacheBypassed | Should -BeFalse
        $result.Message | Should -Match 'may have come from memory'
    }

    It 'never retries a real read error from memory' {
        Mock Read-KeeperDriveTestFile -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{ Success = $false; Reason = 'ReadbackFailed'; BytesRead = 0L; Hash = $null } }
        $result = Test-GroundskeeperDrive -Path $TestDrive -WriteVerify -SizeMB 1 -Confirm:$false
        $result.Reason | Should -Be ReadbackFailed
        $result.TemporaryFileRemoved | Should -BeTrue
        Should -Invoke Read-KeeperDriveTestFile -ModuleName DivergentCortex.Groundskeeper -Times 1 -Exactly
    }

    It 'removes a partial file only when the write stopped early and the prefix matches' {
        $path = Join-Path $TestDrive 'partial.bin'
        $bytes = [byte[]](1..64)
        [IO.File]::WriteAllBytes($path, $bytes)
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Path = $path; Prefix = [Convert]::ToBase64String($bytes, 0, 32) } {
            param($Path, $Prefix)
            (Remove-KeeperDriveTestFile -Path $Path -Length 1MB -Prefix $Prefix).Success | Should -BeFalse
            (Remove-KeeperDriveTestFile -Path $Path -Length 1MB -Prefix ('A' * 44) -Incomplete).Success | Should -BeFalse
            [IO.File]::Exists($Path) | Should -BeTrue
            (Remove-KeeperDriveTestFile -Path $Path -Length 1MB -Prefix $Prefix -Incomplete).Success | Should -BeTrue
        }
        [IO.File]::Exists($path) | Should -BeFalse
    }
}

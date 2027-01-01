#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
    .SYNOPSIS
        Pester coverage for the storage scan: the folder worker, the wave scan and the mount list.

    .NOTES
        #  /====================================================================\
        #  |                                                                    |
        #  |   .---.     G R O U N D S K E E P E R                              |
        #  |   |___|                                                            |
        #  |     |       D I V E R G E N T   C O R T E X                        |
        #  |     |                                                              |
        #  |   .-^-.     Author     : Curtis Leggett                            |
        #  |   |   |     Copyright  : 2026 Divergent Cortex                     |
        #  |    \ /      License    : MIT                                       |
        #  |     V       Version    : See docs/CHANGELOG.md                     |
        #  |                                                                    |
        #  |====================================================================|
        #  |                                                                    |
        #  |         One man's preservation...                                  |
        #  |                       is another man's infestation.                |
        #  |                                                                    |
        #  \====================================================================/

    .DESCRIPTION
        Builds a small folder tree and proves sizes roll up across waves, links are listed and not
        followed, other-filesystem folders are listed and not entered, unreadable folders are listed,
        and a wave the pool reports as incomplete stops the scan with Complete false.

    .EXAMPLE
        Invoke-Pester -Path ./Tests/Get-KeeperDirectoryScan.Tests.ps1 -Output Detailed
#>

BeforeDiscovery {
    $script:OnLinux = [bool]($IsLinux)
}

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module DivergentCortex.Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'DivergentCortex.Groundskeeper.psd1') -Force -ErrorAction Stop

    function Get-ExpectedDiskBytes {
        param([string]$Path, [string[]]$Exclude = @())
        if (-not $IsLinux) { return $null }
        $arguments = @('-x', '-B1', '-s') + @($Exclude | ForEach-Object { "--exclude=$_" }) + @($Path)
        $text = & du @arguments 2>$null
        [long](([string]($text | Select-Object -First 1)) -split '\s+')[0]
    }

    function New-ScanFixture {
        param([string]$Base)
        $null = New-Item -ItemType Directory -Path (Join-Path $Base 'a/b/c/d/e/f') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $Base 'g') -Force
        [System.IO.File]::WriteAllBytes((Join-Path $Base 'top.txt'), [byte[]]::new(100))
        [System.IO.File]::WriteAllBytes((Join-Path $Base 'a/one.bin'), [byte[]]::new(2000))
        [System.IO.File]::WriteAllBytes((Join-Path $Base 'a/b/c/d/e/f/deep.log'), [byte[]]::new(3000))
        [System.IO.File]::WriteAllBytes((Join-Path $Base 'a/b/c/d/e/big.dat'), [byte[]]::new(2097152))
        [System.IO.File]::WriteAllBytes((Join-Path $Base 'g/two.bin'), [byte[]]::new(500))
    }
}

Describe 'Read-KeeperDirectoryWorker' {
    It 'opens the requested levels, hands back the rest as frontier and ranks large files' {
        $base = Join-Path $TestDrive 'worker'
        New-ScanFixture -Base $base
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $base } {
            param($Base)
            $record = Read-KeeperDirectoryWorker -Item $Base -Levels 2
            $record.Path.Count | Should -Be 3
            $record.Path[0] | Should -Be $Base
            $record.Parent[0] | Should -Be ''
            $record.DirectBytes[0] | Should -Be 100
            $record.Frontier.Count | Should -Be 1
            $record.Frontier[0][0] | Should -Be (Join-Path $Base 'a/b')
            $record.Frontier[0][1] | Should -Be (Join-Path $Base 'a')
            $record.Extension['.bin'][0] | Should -Be 2500
            $record.Extension['.bin'][1] | Should -Be 2
        }
    }

    It 'returns the large file with its size' {
        $base = Join-Path $TestDrive 'worker-large'
        New-ScanFixture -Base $base
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $base } {
            param($Base)
            $record = Read-KeeperDirectoryWorker -Item $Base -Levels 8
            $record.Frontier.Count | Should -Be 0
            @($record.LargeFile).Count | Should -Be 1
            $record.LargeFile[0].Bytes | Should -Be 2097152
        }
    }
}

Describe 'Get-KeeperDirectoryScan' {
    It 'rolls sizes and file counts up across several waves' {
        $base = Join-Path $TestDrive 'rollup'
        New-ScanFixture -Base $base
        $expected = Get-ExpectedDiskBytes -Path $base
        $expectedA = Get-ExpectedDiskBytes -Path (Join-Path $base 'a')
        $expectedLarge = Get-ExpectedDiskBytes -Path (Join-Path $base 'a/b/c/d/e/big.dat')
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $base; Expected = $expected; ExpectedA = $expectedA; ExpectedLarge = $expectedLarge } {
            param($Base, $Expected, $ExpectedA, $ExpectedLarge)
            $scan = Get-KeeperDirectoryScan -Path $Base -Levels 2
            $scan.Success | Should -BeTrue
            $scan.Complete | Should -BeTrue
            $scan.WaveCount | Should -BeGreaterThan 1
            $scan.DirectoryCount | Should -Be 8
            if ($null -ne $Expected) { $scan.TotalBytes | Should -Be $Expected } else { $scan.TotalBytes | Should -BeGreaterOrEqual 2102752 }
            $scan.FolderTotalLength[0] | Should -Be 2102752
            $scan.TotalFiles | Should -Be 5
            $scan.WorkerFailureCount | Should -Be 0
            $scan.FolderTotalBytes[0] | Should -Be $scan.TotalBytes
            $scan.FolderParent[0] | Should -Be -1
            $a = [array]::IndexOf($scan.FolderPath, (Join-Path $Base 'a'))
            if ($null -ne $ExpectedA) { $scan.FolderTotalBytes[$a] | Should -Be $ExpectedA } else { $scan.FolderTotalBytes[$a] | Should -BeGreaterOrEqual 2102152 }
            $scan.FolderParent[$a] | Should -Be 0
            if ($null -ne $ExpectedLarge) { $scan.LargeFile[0].Bytes | Should -Be $ExpectedLarge } else { $scan.LargeFile[0].Bytes | Should -BeGreaterOrEqual 2097152 }
            $scan.Extension['.log'][0] | Should -BeGreaterOrEqual 3000
            $scan.Extension['.log'][1] | Should -Be 1
        }
    }

    It 'gives the same totals whatever the levels per wave' {
        $base = Join-Path $TestDrive 'levels'
        New-ScanFixture -Base $base
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $base } {
            param($Base)
            $one = Get-KeeperDirectoryScan -Path $Base -Levels 1
            $many = Get-KeeperDirectoryScan -Path $Base -Levels 16
            $one.TotalBytes | Should -Be $many.TotalBytes
            $one.DirectoryCount | Should -Be $many.DirectoryCount
            $one.WaveCount | Should -BeGreaterThan $many.WaveCount
        }
    }

    It 'lists a link and does not follow it' -Skip:(-not $script:OnLinux) {
        $base = Join-Path $TestDrive 'links'
        New-ScanFixture -Base $base
        $null = New-Item -ItemType SymbolicLink -Path (Join-Path $base 'linkdir') -Target (Join-Path $base 'a')
        $expected = Get-ExpectedDiskBytes -Path $base
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $base; Expected = $expected } {
            param($Base, $Expected)
            $scan = Get-KeeperDirectoryScan -Path $Base -Levels 3
            $scan.LinkCount | Should -Be 1
            $scan.Link[0] | Should -Be (Join-Path $Base 'linkdir')
            $scan.FolderTotalLength[0] | Should -Be 2102752
            if ($null -ne $Expected) { $scan.TotalBytes | Should -Be $Expected } else { $scan.TotalBytes | Should -BeGreaterOrEqual 2102752 }
        }
    }

    It 'lists a folder on another filesystem and does not enter it' {
        $base = Join-Path $TestDrive 'boundary'
        New-ScanFixture -Base $base
        $expectedStay = Get-ExpectedDiskBytes -Path $base -Exclude @('g')
        $expectedEntered = Get-ExpectedDiskBytes -Path $base
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $base; ExpectedStay = $expectedStay; ExpectedEntered = $expectedEntered } {
            param($Base, $ExpectedStay, $ExpectedEntered)
            $other = Join-Path $Base 'g'
            Mock Get-KeeperMountPoint { @($other) }
            $scan = Get-KeeperDirectoryScan -Path $Base -Levels 4
            $scan.BoundaryCount | Should -Be 1
            $scan.Boundary[0] | Should -Be $other
            $scan.FolderTotalLength[0] | Should -Be 2102252
            if ($null -ne $ExpectedStay) { $scan.TotalBytes | Should -Be $ExpectedStay } else { $scan.TotalBytes | Should -BeGreaterOrEqual 2102252 }
            $scan.FolderPath | Should -Not -Contain $other
            $entered = Get-KeeperDirectoryScan -Path $Base -Levels 4 -StayOnFilesystem $false
            $entered.FolderTotalLength[0] | Should -Be 2102752
            if ($null -ne $ExpectedEntered) { $entered.TotalBytes | Should -Be $ExpectedEntered } else { $entered.TotalBytes | Should -BeGreaterOrEqual 2102752 }
            $entered.BoundaryCount | Should -Be 0
        }
    }

    It 'lists a folder it cannot read and keeps scanning' -Skip:(-not $script:OnLinux) {
        $base = Join-Path $TestDrive 'unreadable'
        New-ScanFixture -Base $base
        $locked = Join-Path $base 'g'
        [System.IO.File]::SetUnixFileMode($locked, [System.IO.UnixFileMode]::None)
        $expected = Get-ExpectedDiskBytes -Path $base
        try {
            InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $base; Locked = $locked; Expected = $expected } {
                param($Base, $Locked, $Expected)
                $scan = Get-KeeperDirectoryScan -Path $Base -Levels 4
                $scan.Complete | Should -BeTrue
                if ((id -u) -ne '0') {
                    $scan.UnreadableCount | Should -BeGreaterThan 0
                    @($scan.Unreadable | Where-Object { $_.Path -eq $Locked }).Count | Should -Be 1
                    $scan.FolderTotalLength[0] | Should -Be 2102252
                    if ($null -ne $Expected) { $scan.TotalBytes | Should -Be $Expected } else { $scan.TotalBytes | Should -BeGreaterOrEqual 2102252 }
                }
            }
        }
        finally {
            [System.IO.File]::SetUnixFileMode($locked, [System.IO.UnixFileMode]'UserRead, UserWrite, UserExecute')
        }
    }

    It 'returns RootMissing and no folders for a path that does not exist' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Missing = (Join-Path $TestDrive 'no-such-folder') } {
            param($Missing)
            $scan = Get-KeeperDirectoryScan -Path $Missing
            $scan.Success | Should -BeFalse
            $scan.Complete | Should -BeFalse
            $scan.Reason | Should -Be 'RootMissing'
            $scan.DirectoryCount | Should -Be 0
            $scan.TotalBytes | Should -Be 0
        }
    }

    It 'stops with WaveIncomplete when the pool returns fewer reads than folders' {
        $base = Join-Path $TestDrive 'incomplete'
        New-ScanFixture -Base $base
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $base } {
            param($Base)
            Mock Invoke-RunspacePool { @() }
            $scan = Get-KeeperDirectoryScan -Path $Base -Levels 2
            $scan.Success | Should -BeFalse
            $scan.Complete | Should -BeFalse
            $scan.Reason | Should -Be 'WaveIncomplete'
            $scan.DirectoryCount | Should -Be 0
        }
    }
}

Describe 'Get-KeeperMountPoint' {
    It 'lists mount points as strings without the root on Linux' -Skip:(-not $script:OnLinux) {
        InModuleScope DivergentCortex.Groundskeeper {
            $mount = @(Get-KeeperMountPoint)
            $mount.Count | Should -BeGreaterThan 0
            $mount | Should -Contain '/proc'
            $mount | Should -Not -Contain '/'
        }
    }

    It 'returns an empty list where there is no mount table' -Skip:($script:OnLinux) {
        InModuleScope DivergentCortex.Groundskeeper {
            @(Get-KeeperMountPoint).Count | Should -Be 0
        }
    }
}

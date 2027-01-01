

#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the places found by size and name: huge files, backup-like, log and large folders.

.DESCRIPTION
    Builds a small folder tree under TestDrive with small limits in the catalog Review block, then runs
    the finder with that tree as the scan root. Proves a huge file is named, a folder named like a backup
    and a log folder are named with their kind, a folder whose contents are already listed is left out,
    a folder that holds only part of what is listed is shown with the part left over, and no byte is
    counted in two places.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Get-KeeperFoundPlace.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module DivergentCortex.Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'DivergentCortex.Groundskeeper.psd1') -Force -ErrorAction Stop

    function New-Payload {
        param([string]$Folder, [int]$Bytes, [string]$Name = 'data.bin')
        $null = New-Item -ItemType Directory -Path $Folder -Force
        [System.IO.File]::WriteAllBytes((Join-Path $Folder $Name), [byte[]]::new($Bytes))
    }

    $mebi = 1048576
    $base = Join-Path $TestDrive 'found'
    New-Payload -Folder (Join-Path $base 'data/backups-old') -Bytes (3 * $mebi)
    New-Payload -Folder (Join-Path $base 'data/logs') -Bytes (3 * $mebi)
    New-Payload -Folder (Join-Path $base 'data/big/a') -Bytes (6 * $mebi) -Name 'huge.bin'
    New-Payload -Folder (Join-Path $base 'mix/logs') -Bytes (3 * $mebi)
    New-Payload -Folder (Join-Path $base 'mix/plain') -Bytes (4 * $mebi)
    $script:Base = $base
    $script:Catalog = Join-Path $TestDrive 'found.psd1'
    Set-Content -LiteralPath $script:Catalog -Value @"
@{
  Items = @(
    @{ Id = 'Nothing'; Name = 'Nothing here'; Group = 'Investigate'; Mode = 'None'; Platform = 'Any'; Path = @('$base/nothing'); What = 'absent'; IfGone = 'none' }
  )
  Review = @{
    ShareOfDriveUsedPercent = 1
    ShareMinimumBytes = 5242880
    HugeFileBytes = 5242880
    BackupMinimumBytes = 1048576
    BackupMinimumAgeDays = 0
    LogFolderBytes = 2097152
    LargeFileListBytes = 1048576
    LargestFileCount = 5
  }
}
"@
}

Describe 'Get-KeeperStorageFinding found places' {
    BeforeAll {
        Mock Get-KeeperActiveProcessPath -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{ Success = $true; Paths = @(); ProcessCount = 1; Unreadable = 0; Reduced = $false } }
        $script:Result = InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Catalog = $script:Catalog; Base = $script:Base } {
            param($Catalog, $Base)
            Get-KeeperStorageFinding -CatalogPath $Catalog -ScanRoot $Base
        }
        $script:Row = @($script:Result.Finding)
        $script:Root = [System.IO.Path]::GetFullPath($script:Base)
    }

    It 'succeeds and lists everything it names as Investigate' {
        $script:Result.Success | Should -BeTrue
        $script:Row.Count | Should -BeGreaterThan 0
        @($script:Row | Where-Object { $_.Group -ne 'Investigate' -or $_.CanClean }).Count | Should -Be 0
    }

    It 'names a huge file with its size' {
        $file = @($script:Row | Where-Object { $_.Kind -eq 'Huge file' })
        $file.Count | Should -Be 1
        $file[0].Path | Should -Be (Join-Path $script:Root 'data/big/a/huge.bin')
        $file[0].SizeBytes | Should -BeGreaterOrEqual (6 * 1048576)
        $file[0].FileCount | Should -Be 1
    }

    It 'names a folder that looks like a backup' {
        $backup = @($script:Row | Where-Object { $_.Kind -eq 'Backup or snapshot' })
        $backup.Count | Should -Be 1
        $backup[0].Path | Should -Be (Join-Path $script:Root 'data/backups-old')
    }

    It 'names every log folder over the limit' {
        $logs = @($script:Row | Where-Object { $_.Kind -eq 'Log folder' } | ForEach-Object { $_.Path } | Sort-Object)
        $logs | Should -Be @((Join-Path $script:Root 'data/logs'), (Join-Path $script:Root 'mix/logs'))
    }

    It 'leaves out a folder whose contents are already listed' {
        $paths = @($script:Row | ForEach-Object { $_.Path })
        $paths | Should -Not -Contain (Join-Path $script:Root 'data')
        $paths | Should -Not -Contain (Join-Path $script:Root 'data/big')
        $paths | Should -Not -Contain (Join-Path $script:Root 'data/big/a')
    }

    It 'shows a folder that holds only part of what is listed with the part left over' {
        $mix = @($script:Row | Where-Object { $_.Path -eq (Join-Path $script:Root 'mix') })
        $mix.Count | Should -Be 1
        $mix[0].Kind | Should -Be 'Large folder'
        $mix[0].SizeBytes | Should -BeGreaterOrEqual (4 * 1048576)
        $mix[0].SizeBytes | Should -BeLessThan (7 * 1048576)
        $mix[0].Why | Should -BeLike '*not counting the places listed on their own*'
    }

    It 'states the share of the used space when the drive is larger than 2 GiB' {
        $named = InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Catalog = $script:Catalog; Scan = $script:Result.Scan } {
            param($Catalog, $Scan)
            $read = Read-KeeperCatalog -CatalogPath $Catalog
            $read.Review['ShareOfDriveUsedPercent'] = 0
            Get-KeeperFoundPlace -Catalog $read -Scan $Scan -UsedBytes 1823502020608
        }
        $mix = @($named | Where-Object { $_.Id -eq "Found:$(Join-Path $script:Root 'mix')" })
        $mix.Count | Should -Be 1
        $mix[0].What | Should -BeLike '*of the used space*'
    }

    It 'counts no byte in two places' {
        $sum = [long]0
        foreach ($row in $script:Row) { $sum += $row.SizeBytes }
        $sum | Should -BeLessOrEqual $script:Result.Scan.TotalBytes
    }
}

Describe 'Get-KeeperFoundPlace many small files' {
    BeforeAll {
        $script:Place = InModuleScope DivergentCortex.Groundskeeper {
            $root = [System.IO.Path]::GetFullPath((Join-Path $TestDrive 'fake'))
            $path = @($root, (Join-Path $root 'many'), (Join-Path $root 'few'), (Join-Path $root 'bigfiles'))
            $index = [System.Collections.Generic.Dictionary[string, int]]::new([System.StringComparer]::Ordinal)
            for ($i = 0; $i -lt $path.Count; $i++) { $index[$path[$i]] = $i }
            $files = [long[]]@(240000, 120000, 10, 120000)
            $bytes = [long[]]@(([long]120000 * 1000 + 1000000 + [long]120000 * 1000000), ([long]120000 * 1000), 1000000, ([long]120000 * 1000000))
            $scan = [pscustomobject]@{
                FolderPath = $path; FolderParent = [int[]]@(-1, 0, 0, 0); FolderTotalBytes = $bytes; FolderTotalLength = $bytes
                FolderTotalFiles = $files; FolderNewestTicks = [long[]]@(1, 1, 1, 1); Index = $index; LargeFile = @(); TotalBytes = $bytes[0]
            }
            $review = @{
                ShareOfDriveUsedPercent = 50; ShareMinimumBytes = [long]1e13; StaleMinimumBytes = [long]1e13; StaleDays = 180
                BackupMinimumBytes = [long]1e13; BackupMinimumAgeDays = 30; LogFolderBytes = [long]1e13; CopyMinimumBytes = [long]1e13
                HugeFileBytes = [long]1e13; ContainerShare = 0.5; LargestFileCount = 1; ManySmallFilesCount = 100000; SmallFileAverageBytes = 65536
            }
            @(Get-KeeperFoundPlace -Catalog ([pscustomobject]@{ Review = $review }) -Scan $scan -UsedBytes ([long]1e12))
        }
    }

    It 'names a folder with many small files and states the count and average' {
        $many = @($script:Place | Where-Object { $_.Kind -eq 'Many small files' })
        $many.Count | Should -Be 1
        $many[0].Folder[0] | Should -BeLike '*many'
        $many[0].What | Should -BeLike '*120000 files averaging*'
    }

    It 'leaves out folders with few files or with large files' {
        @($script:Place | Where-Object { $_.Folder[0] -like '*few' -or $_.Folder[0] -like '*bigfiles' }).Count | Should -Be 0
    }
}

Describe 'Get-KeeperFoundPlace old large files by kind' {
    BeforeAll {
        $script:Old = InModuleScope DivergentCortex.Groundskeeper {
            $mebi = [long]1048576
            $root = [System.IO.Path]::GetFullPath((Join-Path $TestDrive 'fake'))
            $path = @($root, (Join-Path $root 'media'))
            $index = [System.Collections.Generic.Dictionary[string, int]]::new([System.StringComparer]::Ordinal)
            for ($i = 0; $i -lt $path.Count; $i++) { $index[$path[$i]] = $i }
            $oldTicks = [datetime]::UtcNow.AddDays(-400).Ticks
            $newTicks = [datetime]::UtcNow.AddDays(-2).Ticks
            $file = @(
                [pscustomobject]@{ Path = (Join-Path $path[1] 'one.iso'); Bytes = 300 * $mebi; Written = $oldTicks }
                [pscustomobject]@{ Path = (Join-Path $path[1] 'two.ISO'); Bytes = 400 * $mebi; Written = $oldTicks }
                [pscustomobject]@{ Path = (Join-Path $path[1] 'fresh.iso'); Bytes = 500 * $mebi; Written = $newTicks }
                [pscustomobject]@{ Path = (Join-Path $path[1] 'film.mp4'); Bytes = 260 * $mebi; Written = $oldTicks }
            )
            $scan = [pscustomobject]@{
                FolderPath = $path; FolderParent = [int[]]@(-1, 0); FolderTotalBytes = [long[]]@((1460 * $mebi), (1460 * $mebi)); FolderTotalLength = [long[]]@((1460 * $mebi), (1460 * $mebi))
                FolderTotalFiles = [long[]]@(4, 4); FolderNewestTicks = [long[]]@($newTicks, $newTicks); Index = $index; LargeFile = $file; TotalBytes = 1460 * $mebi
            }
            $review = @{
                ShareOfDriveUsedPercent = 50; ShareMinimumBytes = [long]1e13; StaleMinimumBytes = [long]1e13; StaleDays = 180
                BackupMinimumBytes = [long]1e13; BackupMinimumAgeDays = 30; LogFolderBytes = [long]1e13; CopyMinimumBytes = [long]1e13
                HugeFileBytes = [long]1e13; ContainerShare = 0.5; LargestFileCount = 1; LargeFileListBytes = 256 * $mebi
            }
            @(Get-KeeperFoundPlace -Catalog ([pscustomobject]@{ Review = $review }) -Scan $scan -UsedBytes ([long]1e12))
        }
    }

    It 'groups old large files by kind with the count and total size' {
        $image = @($script:Old | Where-Object { $_.Id -eq 'OldFiles:disk image' })
        $image.Count | Should -Be 1
        $image[0].Kind | Should -Be 'Old large files'
        $image[0].Measured.Files | Should -Be 2
        $image[0].Measured.Bytes | Should -Be (700 * 1048576)
        @($image[0].Folder).Count | Should -Be 2
        @($script:Old | Where-Object { $_.Id -eq 'OldFiles:video' }).Count | Should -Be 1
    }

    It 'leaves out a large file that is recent' {
        @($script:Old | ForEach-Object { $_.Folder } | Where-Object { $_ -like '*fresh.iso' }).Count | Should -Be 0
        @($script:Old).Count | Should -Be 2
    }
}

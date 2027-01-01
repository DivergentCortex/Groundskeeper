#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the storage catalog finding, the drive list and the default Get-Groundskeeper report.

.DESCRIPTION
    Writes small catalogs under TestDrive with absolute paths, so no real cache folder is read.
    Proves the Safe and Investigate groups, in-use detection, rejected entries, the refusal of a
    home folder entry, links left out, empty places left out, the id filter, the drive list and
    the shared row type of the default report.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Get-KeeperStorageFinding.Tests.ps1 -Output Detailed
#>

BeforeDiscovery {
    $script:OnLinux = [bool]($IsLinux)
}

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module DivergentCortex.Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'DivergentCortex.Groundskeeper.psd1') -Force -ErrorAction Stop

    function Get-ExpectedDiskBytes {
        param([string]$Path)
        if (-not $IsLinux) { return $null }
        $text = @(& du -x -B1 -s $Path 2>$null)
        [long](([string]($text | Select-Object -Last 1)) -split '\s+')[0]
    }

    function New-CacheFolder {
        param([string]$Path, [int]$Bytes)
        $null = New-Item -ItemType Directory -Path $Path -Force
        if ($Bytes -gt 0) { [System.IO.File]::WriteAllBytes((Join-Path $Path 'data.bin'), [byte[]]::new($Bytes)) }
    }

    function New-CatalogFile {
        param([string]$Path, [object[]]$Entry)
        $text = foreach ($item in $Entry) {
            $paths = ($item.Path | ForEach-Object { "'" + $_ + "'" }) -join ', '
            "@{ Id = '$($item.Id)'; Name = '$($item.Name)'; Group = '$($item.Group)'; Platform = 'Any'; Mode = '$($item.Mode)'; Path = @($paths); What = 'what $($item.Id)'; IfGone = 'gone $($item.Id)' }"
        }
        Set-Content -LiteralPath $Path -Value ("@{ Items = @(`n" + ($text -join "`n") + "`n) }")
    }
}

Describe 'Get-KeeperStorageFinding' {
    BeforeEach {
        Mock Get-KeeperActiveProcessPath -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{ Success = $true; Paths = @(); ProcessCount = 1; Unreadable = 0; Reduced = $false } }
    }

    It 'splits Safe to clean from Investigate, sizes each place and lists Investigate first, then the largest Safe place' {
        $base = Join-Path $TestDrive 'groups'
        New-CacheFolder -Path (Join-Path $base 'small') -Bytes 1000
        New-CacheFolder -Path (Join-Path $base 'large') -Bytes 5000
        New-CacheFolder -Path (Join-Path $base 'models') -Bytes 9000
        $catalog = Join-Path $TestDrive 'groups.psd1'
        New-CatalogFile -Path $catalog -Entry @(
            @{ Id = 'SmallCache'; Name = 'Small cache'; Group = 'Safe'; Mode = 'Contents'; Path = @((Join-Path $base 'small')) }
            @{ Id = 'LargeCache'; Name = 'Large cache'; Group = 'Safe'; Mode = 'Contents'; Path = @((Join-Path $base 'large')) }
            @{ Id = 'Models'; Name = 'Models'; Group = 'Investigate'; Mode = 'None'; Path = @((Join-Path $base 'models')) })
        $expectedLarge = Get-ExpectedDiskBytes -Path (Join-Path $base 'large')
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Catalog = $catalog; ExpectedLarge = $expectedLarge } {
            param($Catalog, $ExpectedLarge)
            $result = Get-KeeperStorageFinding -CatalogPath $Catalog
            $result.Success | Should -BeTrue
            @($result.Finding | ForEach-Object { $_.Id }) | Should -Be @('Models', 'LargeCache', 'SmallCache')
            $result.Finding[1].Group | Should -Be 'Safe to clean'
            if ($null -ne $ExpectedLarge) { $result.Finding[1].SizeBytes | Should -Be $ExpectedLarge } else { $result.Finding[1].SizeBytes | Should -BeGreaterOrEqual 5000 }
            $result.Finding[1].Status | Should -Be 'Ready'
            $result.Finding[1].CanClean | Should -BeTrue
            $result.Finding[0].Group | Should -Be 'Investigate'
            $result.Finding[0].Status | Should -Be 'Investigate'
            $result.Finding[0].CanClean | Should -BeFalse
            $result.Finding[0].PSObject.TypeNames[0] | Should -Be 'Groundskeeper.StorageRow'
            $result.Finding[0].PSObject.TypeNames | Should -Contain 'Groundskeeper.StorageFinding'
        }
    }

    It 'marks a place In use and not cleanable when a running process holds a file inside it' {
        $base = Join-Path $TestDrive 'inuse'
        New-CacheFolder -Path (Join-Path $base 'busy') -Bytes 2000
        $catalog = Join-Path $TestDrive 'inuse.psd1'
        New-CatalogFile -Path $catalog -Entry @(@{ Id = 'Busy'; Name = 'Busy cache'; Group = 'Safe'; Mode = 'Contents'; Path = @((Join-Path $base 'busy')) })
        $heldFile = Join-Path (Join-Path $base 'busy') 'data.bin'
        $heldMock = [scriptblock]::Create("[pscustomobject]@{ Success = `$true; Paths = @('$heldFile'); ProcessCount = 1; Unreadable = 0; Reduced = `$false }")
        Mock Get-KeeperActiveProcessPath -ModuleName DivergentCortex.Groundskeeper $heldMock
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Catalog = $catalog } {
            param($Catalog)
            $result = Get-KeeperStorageFinding -CatalogPath $Catalog
            $result.Finding[0].Status | Should -Be 'In use'
            $result.Finding[0].InUse | Should -BeTrue
            $result.Finding[0].CanClean | Should -BeFalse
        }
    }

    It 'treats a place as not checked and not cleanable when the process scan did not succeed' {
        $base = Join-Path $TestDrive 'unchecked'
        New-CacheFolder -Path (Join-Path $base 'cache') -Bytes 2000
        $catalog = Join-Path $TestDrive 'unchecked.psd1'
        New-CatalogFile -Path $catalog -Entry @(@{ Id = 'Cache'; Name = 'Cache'; Group = 'Safe'; Mode = 'Contents'; Path = @((Join-Path $base 'cache')) })
        Mock Get-KeeperActiveProcessPath -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{ Success = $false; Paths = @(); ProcessCount = 0; Unreadable = 0; Reduced = $true } }
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Catalog = $catalog } {
            param($Catalog)
            $result = Get-KeeperStorageFinding -CatalogPath $Catalog
            $result.Finding[0].Status | Should -Be 'Not checked'
            $result.Finding[0].CanClean | Should -BeFalse
        }
    }

    It 'names a rejected entry, keeps the good ones and reports Success false' {
        $base = Join-Path $TestDrive 'rejected'
        New-CacheFolder -Path (Join-Path $base 'good') -Bytes 700
        New-CacheFolder -Path (Join-Path $base 'bad') -Bytes 700
        $catalog = Join-Path $TestDrive 'rejected.psd1'
        New-CatalogFile -Path $catalog -Entry @(
            @{ Id = 'Good'; Name = 'Good'; Group = 'Safe'; Mode = 'Contents'; Path = @((Join-Path $base 'good')) }
            @{ Id = 'BadMode'; Name = 'Bad'; Group = 'Investigate'; Mode = 'Contents'; Path = @((Join-Path $base 'bad')) }
            @{ Id = 'BadGroup'; Name = 'Bad'; Group = 'Maybe'; Mode = 'None'; Path = @((Join-Path $base 'bad')) })
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Catalog = $catalog } {
            param($Catalog)
            $result = Get-KeeperStorageFinding -CatalogPath $Catalog
            $result.Success | Should -BeFalse
            $result.Reason | Should -Be 'EntryRejected'
            @($result.Rejected | Sort-Object) | Should -Be @('BadGroup', 'BadMode')
            @($result.Finding).Count | Should -Be 1
            $result.Finding[0].Id | Should -Be 'Good'
        }
    }

    It 'refuses a removable entry that is the home folder and never lists it' {
        $catalog = Join-Path $TestDrive 'home.psd1'
        $homeFolder = $HOME
        New-CatalogFile -Path $catalog -Entry @(@{ Id = 'WholeHome'; Name = 'Home'; Group = 'Safe'; Mode = 'Contents'; Path = @($homeFolder) })
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Catalog = $catalog } {
            param($Catalog)
            $result = Get-KeeperStorageFinding -CatalogPath $Catalog
            @($result.Finding).Count | Should -Be 0
            Should -Invoke Get-KeeperActiveProcessPath -ModuleName DivergentCortex.Groundskeeper -Times 0
        }
    }

    It 'leaves out an empty place and a missing place' {
        $base = Join-Path $TestDrive 'empty'
        New-CacheFolder -Path (Join-Path $base 'none') -Bytes 0
        $catalog = Join-Path $TestDrive 'empty.psd1'
        New-CatalogFile -Path $catalog -Entry @(
            @{ Id = 'Empty'; Name = 'Empty'; Group = 'Safe'; Mode = 'Contents'; Path = @((Join-Path $base 'none')) }
            @{ Id = 'Missing'; Name = 'Missing'; Group = 'Safe'; Mode = 'Contents'; Path = @((Join-Path $base 'nothing-here')) })
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Catalog = $catalog } {
            param($Catalog)
            $result = Get-KeeperStorageFinding -CatalogPath $Catalog
            $result.Success | Should -BeTrue
            @($result.Finding).Count | Should -Be 0
        }
    }

    It 'does not follow a link named as a place' -Skip:(-not $script:OnLinux) {
        $base = Join-Path $TestDrive 'link'
        New-CacheFolder -Path (Join-Path $base 'real') -Bytes 3000
        $null = New-Item -ItemType SymbolicLink -Path (Join-Path $base 'shortcut') -Target (Join-Path $base 'real')
        $catalog = Join-Path $TestDrive 'link.psd1'
        New-CatalogFile -Path $catalog -Entry @(@{ Id = 'Shortcut'; Name = 'Shortcut'; Group = 'Safe'; Mode = 'Contents'; Path = @((Join-Path $base 'shortcut')) })
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Catalog = $catalog } {
            param($Catalog)
            $result = Get-KeeperStorageFinding -CatalogPath $Catalog
            @($result.Finding).Count | Should -Be 0
        }
    }

    It 'limits the result to the ids asked for' {
        $base = Join-Path $TestDrive 'filter'
        New-CacheFolder -Path (Join-Path $base 'one') -Bytes 100
        New-CacheFolder -Path (Join-Path $base 'two') -Bytes 200
        $catalog = Join-Path $TestDrive 'filter.psd1'
        New-CatalogFile -Path $catalog -Entry @(
            @{ Id = 'One'; Name = 'One'; Group = 'Safe'; Mode = 'Contents'; Path = @((Join-Path $base 'one')) }
            @{ Id = 'Two'; Name = 'Two'; Group = 'Safe'; Mode = 'Contents'; Path = @((Join-Path $base 'two')) })
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Catalog = $catalog } {
            param($Catalog)
            $result = Get-KeeperStorageFinding -CatalogPath $Catalog -ItemId 'Two'
            @($result.Finding).Count | Should -Be 1
            $result.Finding[0].Id | Should -Be 'Two'
        }
    }

    It 'reports a missing catalog without throwing' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Missing = (Join-Path $TestDrive 'no-such-catalog.psd1') } {
            param($Missing)
            $result = Get-KeeperStorageFinding -CatalogPath $Missing
            $result.Success | Should -BeFalse
            $result.Reason | Should -Be 'CatalogMissing'
            @($result.Finding).Count | Should -Be 0
        }
    }

    It 'ships a catalog whose entries all pass its own checks' {
        InModuleScope DivergentCortex.Groundskeeper {
            $result = Get-KeeperStorageFinding
            @($result.Rejected).Count | Should -Be 0
            $result.Reason | Should -BeNullOrEmpty
        }
    }
}

Describe 'Get-KeeperDriveSpace' {
    It 'lists real drives of at least 1 GiB with the shared row type and no repeated bind mount' {
        InModuleScope DivergentCortex.Groundskeeper {
            $result = Get-KeeperDriveSpace
            $result.Success | Should -BeTrue
            foreach ($drive in @($result.Drive)) {
                $drive.PSObject.TypeNames[0] | Should -Be 'Groundskeeper.StorageRow'
                $drive.TotalBytes | Should -BeGreaterOrEqual 1073741824
                $drive.UsedBytes | Should -Be ($drive.TotalBytes - $drive.FreeBytes)
            }
            $pairs = @($result.Drive | ForEach-Object { '{0}|{1}|{2}' -f $_.Format, $_.TotalBytes, [math]::Floor($_.FreeBytes / 268435456) })
            @($pairs | Select-Object -Unique).Count | Should -Be $pairs.Count
        }
    }
}

Describe 'Get-Groundskeeper default report' {
    BeforeAll {
        InModuleScope DivergentCortex.Groundskeeper {
            Mock Get-KeeperStorageFinding {
                $rows = foreach ($spec in @(
                        @{ Id = 'A'; Group = 'Safe to clean'; Size = 300; Clean = $true }
                        @{ Id = 'B'; Group = 'Safe to clean'; Size = 100; Clean = $false }
                        @{ Id = 'C'; Group = 'Investigate'; Size = 900; Clean = $false })) {
                    $row = [pscustomobject]@{ RecordType = 'StorageFinding'; Group = $spec.Group; Id = $spec.Id; Name = $spec.Id; SizeBytes = [long]$spec.Size; CanClean = $spec.Clean }
                    $row.PSObject.TypeNames.Insert(0, 'Groundskeeper.StorageFinding')
                    $row.PSObject.TypeNames.Insert(0, 'Groundskeeper.StorageRow')
                    $row
                }
                [pscustomobject]@{ Success = $true; Finding = @($rows); Rejected = @(); Reason = $null; ScanSeconds = 0; ExceptionType = $null; Message = $null; ExitCode = 0 }
            }
            Mock Get-KeeperDriveSpace {
                $drive = [pscustomobject]@{ RecordType = 'DriveSpace'; Mount = '/'; Format = 'ext4'; TotalBytes = [long]2000; FreeBytes = [long]500; UsedBytes = [long]1500 }
                $drive.PSObject.TypeNames.Insert(0, 'Groundskeeper.DriveSpace')
                $drive.PSObject.TypeNames.Insert(0, 'Groundskeeper.StorageRow')
                [pscustomobject]@{ Success = $true; Drive = @($drive); Unreadable = @(); Reason = $null }
            }
        }
        $script:Rows = @(Get-Groundskeeper)
    }

    It 'returns findings, one total per group, then the drives, all with one shared row type' {
        @($script:Rows | ForEach-Object { $_.RecordType }) | Should -Be @('StorageFinding', 'StorageFinding', 'StorageFinding', 'StorageTotal', 'StorageTotal', 'DriveSpace')
        @($script:Rows | Where-Object { $_.PSObject.TypeNames[0] -ne 'Groundskeeper.StorageRow' }).Count | Should -Be 0
    }

    It 'totals each group in raw bytes and counts only cleanable places as ready' {
        $safe = $script:Rows | Where-Object { $_.RecordType -eq 'StorageTotal' -and $_.Group -eq 'Safe to clean' }
        $call = $script:Rows | Where-Object { $_.RecordType -eq 'StorageTotal' -and $_.Group -eq 'Investigate' }
        $safe.PlaceCount | Should -Be 2
        $safe.SizeBytes | Should -Be 400
        $safe.ReadyBytes | Should -Be 300
        $call.SizeBytes | Should -Be 900
        $call.ReadyBytes | Should -Be 0
    }

    It 'returns nothing and logs a warning when the catalog cannot be read' {
        Mock Write-Log -ModuleName DivergentCortex.Groundskeeper {}
        Mock Get-KeeperStorageFinding -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{ Success = $false; Finding = @(); Rejected = @(); Reason = 'CatalogMissing'; ScanSeconds = 0; ExceptionType = $null; Message = 'CatalogMissing'; ExitCode = 2 } }
        @(Get-Groundskeeper).Count | Should -Be 0
        Should -Invoke Write-Log -ModuleName DivergentCortex.Groundskeeper -ParameterFilter { $Severity -eq 'Warning' -and $Message -like '*CatalogMissing*' }
    }
}

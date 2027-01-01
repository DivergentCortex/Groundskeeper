#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the storage cleanup behind Invoke-Groundskeeper.

.DESCRIPTION
    Every catalog here points at folders under TestDrive, so nothing real is read or removed.
    Proves the preview removes nothing, -Apply -Force and -Apply -Confirm:$false empty only the
    Safe to clean places that are ready, a link inside a place is removed without touching its
    target, Investigate places and places in use are left alone, a place that becomes busy between
    the list and the delete is skipped, -WhatIf removes nothing, and -Force without -Apply
    changes nothing.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Invoke-Groundskeeper.StorageCleanup.Tests.ps1 -Output Detailed
#>

BeforeDiscovery {
    $script:OnLinux = [bool]($IsLinux)
}

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module DivergentCortex.Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'DivergentCortex.Groundskeeper.psd1') -Force -ErrorAction Stop

    function New-CleanupFixture {
        param([string]$Name)
        $base = Join-Path $TestDrive $Name
        $cache = Join-Path $base 'cache'
        $busy = Join-Path $base 'busy'
        $models = Join-Path $base 'models'
        $outside = Join-Path $base 'outside'
        foreach ($folder in $cache, (Join-Path $cache 'nested/deeper'), $busy, $models, $outside) { $null = New-Item -ItemType Directory -Path $folder -Force }
        [System.IO.File]::WriteAllBytes((Join-Path $cache 'a.bin'), [byte[]]::new(4000))
        [System.IO.File]::WriteAllBytes((Join-Path $cache 'nested/deeper/b.bin'), [byte[]]::new(6000))
        [System.IO.File]::WriteAllBytes((Join-Path $busy 'held.bin'), [byte[]]::new(3000))
        [System.IO.File]::WriteAllBytes((Join-Path $models 'model.bin'), [byte[]]::new(9000))
        [System.IO.File]::WriteAllBytes((Join-Path $outside 'keep.txt'), [byte[]]::new(500))
        if ($IsLinux) { $null = New-Item -ItemType SymbolicLink -Path (Join-Path $cache 'to-outside') -Target $outside }
        $catalog = Join-Path $base 'catalog.psd1'
        $text = @"
@{ Items = @(
    @{ Id = 'Cache'; Name = 'Test cache'; Group = 'Safe'; Platform = 'Any'; Mode = 'Contents'; Path = @('$cache'); What = 'what cache'; IfGone = 'gone cache' }
    @{ Id = 'Busy'; Name = 'Busy cache'; Group = 'Safe'; Platform = 'Any'; Mode = 'Contents'; Path = @('$busy'); What = 'what busy'; IfGone = 'gone busy' }
    @{ Id = 'Models'; Name = 'Test models'; Group = 'Investigate'; Platform = 'Any'; Mode = 'None'; Path = @('$models'); What = 'what models'; IfGone = 'gone models' }
) }
"@
        Set-Content -LiteralPath $catalog -Value $text
        [pscustomobject]@{ Catalog = $catalog; Cache = $cache; Busy = $busy; Models = $models; Outside = $outside }
    }

    function Set-HeldPath {
        param([string]$Path)
        $body = [scriptblock]::Create("[pscustomobject]@{ Success = `$true; Paths = @('$Path'); ProcessCount = 1; Unreadable = 0; Reduced = `$false }")
        Mock Get-KeeperActiveProcessPath -ModuleName DivergentCortex.Groundskeeper $body
    }
}

Describe 'Invoke-Groundskeeper storage cleanup' {
    BeforeEach {
        Mock Read-Host -ModuleName DivergentCortex.Groundskeeper { 'YES' }
    }

    It 'declines literal paths and Investigate IDs without an explicit YES even with Force or Confirm false' {
        $fixture = New-CleanupFixture -Name 'decline'
        Set-HeldPath -Path (Join-Path $fixture.Busy 'held.bin')
        Mock Read-Host -ModuleName DivergentCortex.Groundskeeper { '' }
        $rows = @(Invoke-Groundskeeper -Apply -Force -CatalogPath $fixture.Catalog -ItemId Models)
        ($rows | Where-Object RecordType -eq StorageFinding).Status | Should -Be Declined
        $rows = @(Invoke-Groundskeeper -Apply -Confirm:$false -Path $fixture.Models)
        ($rows | Where-Object RecordType -eq StorageFinding).Status | Should -Be Declined
        Test-Path (Join-Path $fixture.Models 'model.bin') | Should -BeTrue
        Should -Invoke Read-Host -ModuleName DivergentCortex.Groundskeeper -Times 2 -Exactly
    }
    It 'takes -Force' {
        (Get-Command Invoke-Groundskeeper).Parameters.ContainsKey('Force') | Should -BeTrue
    }

    It 'shows the list and removes nothing without -Apply' {
        $fixture = New-CleanupFixture -Name 'preview'
        Set-HeldPath -Path (Join-Path $fixture.Busy 'held.bin')
        $rows = @(Invoke-Groundskeeper -CatalogPath $fixture.Catalog -ItemId 'Cache', 'Busy', 'Models')
        @($rows | Where-Object { $_.RecordType -eq 'StorageFinding' }).Count | Should -Be 3
        @($rows | Where-Object { $_.RecordType -eq 'StorageTotal' }).Count | Should -Be 2
        @($rows | Where-Object { $_.RecordType -eq 'CleanupTotal' }).Count | Should -Be 0
        @($rows | Where-Object { $_.PSObject.TypeNames[0] -ne 'Groundskeeper.StorageRow' }).Count | Should -Be 0
        Test-Path -LiteralPath (Join-Path $fixture.Cache 'a.bin') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $fixture.Cache 'nested/deeper/b.bin') | Should -BeTrue
    }

    It 'changes nothing when -Force is given without -Apply' {
        $fixture = New-CleanupFixture -Name 'forceonly'
        Set-HeldPath -Path (Join-Path $fixture.Busy 'held.bin')
        $rows = @(Invoke-Groundskeeper -Force -CatalogPath $fixture.Catalog)
        @($rows | Where-Object { $_.RecordType -eq 'CleanupTotal' }).Count | Should -Be 0
        Test-Path -LiteralPath (Join-Path $fixture.Cache 'a.bin') | Should -BeTrue
    }

    It 'empties only the ready safe place with -Apply -Force and leaves the folder, the busy place and Investigate alone' {
        $fixture = New-CleanupFixture -Name 'apply'
        Set-HeldPath -Path (Join-Path $fixture.Busy 'held.bin')
        $rows = @(Invoke-Groundskeeper -Apply -Force -CatalogPath $fixture.Catalog)
        $cache = $rows | Where-Object { $_.Id -eq 'Cache' }
        $busy = $rows | Where-Object { $_.Id -eq 'Busy' }
        $models = $rows | Where-Object { $_.Id -eq 'Models' }
        $cleanup = $rows | Where-Object { $_.RecordType -eq 'CleanupTotal' }
        $cache.Status | Should -Be 'Removed'
        $cache.FreedBytes | Should -BeGreaterOrEqual 10000
        $busy.Status | Should -Be 'In use'
        $models.Status | Should -Be 'Investigate'
        $cleanup.PlaceCount | Should -Be 1
        $cleanup.SizeBytes | Should -Be $cache.FreedBytes
        $cleanup.FailedCount | Should -Be 0
        Test-Path -LiteralPath $fixture.Cache -PathType Container | Should -BeTrue
        @(Get-ChildItem -LiteralPath $fixture.Cache -Force).Count | Should -Be 0
        Test-Path -LiteralPath (Join-Path $fixture.Busy 'held.bin') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $fixture.Models 'model.bin') | Should -BeTrue
    }

    It 'does the same with -Apply -Confirm:$false' {
        $fixture = New-CleanupFixture -Name 'confirmoff'
        Set-HeldPath -Path (Join-Path $fixture.Busy 'held.bin')
        $rows = @(Invoke-Groundskeeper -Apply -Confirm:$false -CatalogPath $fixture.Catalog)
        ($rows | Where-Object { $_.Id -eq 'Cache' }).Status | Should -Be 'Removed'
        @(Get-ChildItem -LiteralPath $fixture.Cache -Force).Count | Should -Be 0
    }

    It 'removes a link inside a place without touching what it points to' -Skip:(-not $script:OnLinux) {
        $fixture = New-CleanupFixture -Name 'linkinside'
        Set-HeldPath -Path (Join-Path $fixture.Busy 'held.bin')
        $null = Invoke-Groundskeeper -Apply -Force -CatalogPath $fixture.Catalog
        Test-Path -LiteralPath (Join-Path $fixture.Cache 'to-outside') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $fixture.Outside 'keep.txt') | Should -BeTrue
    }

    It 'removes nothing with -WhatIf and marks the place Preview' {
        $fixture = New-CleanupFixture -Name 'whatif'
        Set-HeldPath -Path (Join-Path $fixture.Busy 'held.bin')
        $rows = @(Invoke-Groundskeeper -Apply -WhatIf -CatalogPath $fixture.Catalog)
        ($rows | Where-Object { $_.Id -eq 'Cache' }).Status | Should -Be 'Preview'
        Test-Path -LiteralPath (Join-Path $fixture.Cache 'a.bin') | Should -BeTrue
    }

    It 'skips a place that becomes busy between the list and the delete' {
        $fixture = New-CleanupFixture -Name 'raced'
        $held = Join-Path $fixture.Cache 'a.bin'
        InModuleScope DivergentCortex.Groundskeeper { $script:holdCalls = 0 }
        $body = [scriptblock]::Create("`$script:holdCalls++; `$paths = if (`$script:holdCalls -ge 2) { @('$held') } else { @() }; [pscustomobject]@{ Success = `$true; Paths = `$paths; ProcessCount = 1; Unreadable = 0; Reduced = `$false }")
        Mock Get-KeeperActiveProcessPath -ModuleName DivergentCortex.Groundskeeper $body
        $rows = @(Invoke-Groundskeeper -Apply -Confirm:$false -CatalogPath $fixture.Catalog -ItemId 'Cache')
        ($rows | Where-Object { $_.Id -eq 'Cache' }).Status | Should -Be 'In use'
        ($rows | Where-Object { $_.RecordType -eq 'CleanupTotal' }).PlaceCount | Should -Be 0
        Test-Path -LiteralPath $held | Should -BeTrue
    }

    It 'deletes a named file and a named folder completely and leaves their neighbours alone' {
        $fixture = New-CleanupFixture -Name 'named'
        Set-HeldPath -Path (Join-Path $fixture.Busy 'held.bin')
        $file = Join-Path $fixture.Cache 'a.bin'
        $preview = @(Invoke-Groundskeeper -Path $file, $fixture.Models)
        @($preview | Where-Object { $_.Status -eq 'Ready' }).Count | Should -Be 2
        Test-Path -LiteralPath $file | Should -BeTrue
        $rows = @(Invoke-Groundskeeper -Path $file, $fixture.Models -Apply -Confirm:$false)
        @($rows | Where-Object { $_.Status -eq 'Removed' }).Count | Should -Be 2
        ($rows | Where-Object { $_.RecordType -eq 'CleanupTotal' }).SizeBytes | Should -BeGreaterOrEqual 13000
        Test-Path -LiteralPath $file | Should -BeFalse
        Test-Path -LiteralPath $fixture.Models | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $fixture.Cache 'nested/deeper/b.bin') | Should -BeTrue
    }

    It 'asks for -Force before deleting a named path that is in use, then deletes it' {
        $fixture = New-CleanupFixture -Name 'namedbusy'
        Set-HeldPath -Path (Join-Path $fixture.Busy 'held.bin')
        $rows = @(Invoke-Groundskeeper -Path $fixture.Busy -Apply -Confirm:$false)
        ($rows | Where-Object { $_.RecordType -eq 'StorageFinding' }).Status | Should -Be 'In use'
        Test-Path -LiteralPath $fixture.Busy | Should -BeTrue
        $null = Invoke-Groundskeeper -Path $fixture.Busy -Apply -Force
        Test-Path -LiteralPath $fixture.Busy | Should -BeFalse
    }

    It 'never offers the home folder, a folder above it or a whole drive' {
        foreach ($target in $HOME, (Split-Path -Parent $HOME), [System.IO.Path]::GetPathRoot($HOME)) {
            @(Invoke-Groundskeeper -Path $target | Where-Object { $_.RecordType -eq 'StorageFinding' }).Count | Should -Be 0 -Because $target
        }
    }

    It 'checks the real location of a path that goes through a link' -Skip:(-not $script:OnLinux) {
        $fixture = New-CleanupFixture -Name 'throughlink'
        Set-HeldPath -Path (Join-Path $fixture.Busy 'held.bin')
        # the link must stay inside TestDrive, Pester follows links when it clears the folder
        $row = Invoke-Groundskeeper -Path (Join-Path $fixture.Cache 'to-outside/keep.txt') | Where-Object { $_.RecordType -eq 'StorageFinding' }
        $row.Path | Should -Be (Join-Path $fixture.Outside 'keep.txt')
    }

    It 'refuses an Investigate ID whose folder is a mount point' {
        $fixture = New-CleanupFixture -Name 'mounted'
        $mount = $fixture.Models
        Mock Get-KeeperMountPoint -ModuleName DivergentCortex.Groundskeeper { @($mount) }
        $null = Invoke-Groundskeeper -Apply -Force -CatalogPath $fixture.Catalog -ItemId Models
        Test-Path (Join-Path $fixture.Models 'model.bin') | Should -BeTrue
        Should -Invoke Read-Host -ModuleName DivergentCortex.Groundskeeper -Times 0 -Exactly
    }

    It 'limits the cleanup to the ids asked for' {
        # Confirm the selected Investigate item only.
        $fixture = New-CleanupFixture -Name 'idfilter'
        Set-HeldPath -Path (Join-Path $fixture.Busy 'held.bin')
        $rows = @(Invoke-Groundskeeper -Apply -Force -CatalogPath $fixture.Catalog -ItemId 'Models')
        Test-Path (Join-Path $fixture.Models 'model.bin') | Should -BeFalse
        Should -Invoke Read-Host -ModuleName DivergentCortex.Groundskeeper -Times 1 -Exactly
        @($rows | Where-Object { $_.RecordType -eq 'StorageFinding' }).Count | Should -Be 1
        Test-Path -LiteralPath (Join-Path $fixture.Cache 'a.bin') | Should -BeTrue
    }

    It 'logs the start, the removal and the completion' {
        $fixture = New-CleanupFixture -Name 'logging'
        Set-HeldPath -Path (Join-Path $fixture.Busy 'held.bin')
        Mock Write-Log -ModuleName DivergentCortex.Groundskeeper {}
        $null = Invoke-Groundskeeper -Apply -Force -CatalogPath $fixture.Catalog
        Should -Invoke Write-Log -ModuleName DivergentCortex.Groundskeeper -ParameterFilter { $Message -like 'Starting Invoke-Groundskeeper*' -and $Severity -eq 'Info' }
        Should -Invoke Write-Log -ModuleName DivergentCortex.Groundskeeper -ParameterFilter { $Message -like 'StorageRemove succeeded on*' -and $Severity -eq 'Success' }
        Should -Invoke Write-Log -ModuleName DivergentCortex.Groundskeeper -ParameterFilter { $Message -like 'Storage cleanup completed*' -and $Severity -eq 'Success' }
    }
}

Describe 'Remove-KeeperStorageItem' {
    BeforeEach {
        Mock Get-KeeperActiveProcessPath -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{ Success = $true; Paths = @(); ProcessCount = 1; Unreadable = 0; Reduced = $false } }
    }

    It 'refuses an Investigate place without confirmation even when named' {
        $fixture = New-CleanupFixture -Name 'refuse'
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Catalog = $fixture.Catalog; Models = $fixture.Models } {
            param($Catalog, $Models)
            $result = Remove-KeeperStorageItem -Finding ([pscustomobject]@{ Id = 'Models'; Name = 'Test models' }) -CatalogPath $Catalog
            $result.Success | Should -BeFalse
            $result.Reason | Should -Be ConfirmationRequired
            Test-Path -LiteralPath (Join-Path $Models 'model.bin') | Should -BeTrue
            Test-Path -LiteralPath $Models -PathType Container | Should -BeTrue
        }
    }

    It 'reports an unknown id as already empty and removes nothing' {
        $fixture = New-CleanupFixture -Name 'unknown'
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Catalog = $fixture.Catalog; Cache = $fixture.Cache } {
            param($Catalog, $Cache)
            $result = Remove-KeeperStorageItem -Finding ([pscustomobject]@{ Id = 'NoSuchId'; Name = 'None' }) -CatalogPath $Catalog
            $result.Success | Should -BeTrue
            $result.Reason | Should -Be 'AlreadyEmpty'
            Test-Path -LiteralPath (Join-Path $Cache 'a.bin') | Should -BeTrue
        }
    }

    It 'refuses a place with another drive mounted inside it' -Skip:(-not $OnLinux) {
        $fixture = New-CleanupFixture -Name 'mounted'
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Catalog = $fixture.Catalog; Cache = $fixture.Cache } {
            param($Catalog, $Cache)
            $finding = [pscustomobject]@{ Id = 'Cache'; Name = 'Test cache' }
            Mock Get-KeeperMountPoint { '/proc', "$Cache/nested/deeper" }
            (Remove-KeeperStorageItem -Finding $finding -CatalogPath $Catalog).Reason | Should -Be 'MountInside'
            Mock Get-KeeperMountPoint {}
            (Remove-KeeperStorageItem -Finding $finding -CatalogPath $Catalog).Reason | Should -Be 'MountTableUnreadable'
            Test-Path -LiteralPath (Join-Path $Cache 'a.bin') | Should -BeTrue
        }
    }

    It 'claims no freed space when the place cannot be measured again' {
        $fixture = New-CleanupFixture -Name 'unmeasured'
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Catalog = $fixture.Catalog; Cache = $fixture.Cache } {
            param($Catalog, $Cache)
            $script:scanCalls = 0
            Mock Get-KeeperStorageFinding {
                $script:scanCalls++
                if ($script:scanCalls -gt 1) {
                    return [pscustomobject]@{ Success = $false; Reason = 'ScanIncomplete:WaveFailed'; Finding = @(); ExitCode = 31 }
                }
                $row = [pscustomobject]@{ Id = 'Cache'; Group = 'Safe to clean'; CanClean = $true; InUse = $false; Status = 'Ready'; SizeBytes = 10000; FileCount = 2; Path = $Cache; PathList = @($Cache) }
                [pscustomobject]@{ Success = $true; Reason = ''; Finding = @($row); ExitCode = 0 }
            }
            $result = Remove-KeeperStorageItem -Finding ([pscustomobject]@{ Id = 'Cache'; Name = 'Test cache' }) -CatalogPath $Catalog
            $result.Success | Should -BeFalse
            $result.Reason | Should -Be 'FreedSizeUnknown'
            $result.FreedBytes | Should -Be 0
            $result.RemovedCount | Should -BeGreaterThan 0
        }
    }
}


#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the rule that a test run can only delete inside its own TestDrive.

.DESCRIPTION
    Proves the guard that every delete asks: a path inside TestDrive is allowed, any other path is
    refused, the storage cleanup refuses a catalog outside TestDrive before it scans anything, and
    the two functions that delete files leave a folder outside TestDrive untouched.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Groundskeeper.TestBoundary.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'Groundskeeper.psd1') -Force -ErrorAction Stop

    function New-OutsideFolder {
        $outside = Join-Path ([System.IO.Path]::GetTempPath()) ('keeper-outside-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path (Join-Path $outside 'm/p/v') -Force
        [System.IO.File]::WriteAllBytes((Join-Path $outside 'm/p/v/keep.bin'), [byte[]]::new(2000))
        $outside
    }
}

Describe 'Test-KeeperTestBoundary' {
    It 'sees the Pester run, allows TestDrive and refuses everything else' {
        $inside = Join-Path $TestDrive 'a/b'
        $outside = Join-Path ([System.IO.Path]::GetTempPath()) 'keeper-not-in-testdrive'
        InModuleScope Groundskeeper -Parameters @{ Inside = $inside; Outside = $outside; HomePath = $HOME } {
            param($Inside, $Outside, $HomePath)
            $good = Test-KeeperTestBoundary -Path $Inside
            $good.UnderTest | Should -BeTrue
            $good.Allowed | Should -BeTrue
            (Test-KeeperTestBoundary -Path $Outside).Allowed | Should -BeFalse
            (Test-KeeperTestBoundary -Path $HomePath).Allowed | Should -BeFalse
        }
    }

    It 'does not treat a folder that only shares the TestDrive name as inside it' {
        $sibling = $TestDrive.TrimEnd('/', '\') + '-sibling'
        InModuleScope Groundskeeper -Parameters @{ Sibling = $sibling } {
            param($Sibling)
            (Test-KeeperTestBoundary -Path $Sibling).Allowed | Should -BeFalse
        }
    }
}

Describe 'Storage cleanup under a test run' {
    It 'refuses -Apply -Force on the shipped catalog before it scans or deletes anything' {
        Mock Get-KeeperStorageFinding -ModuleName Groundskeeper { }
        Mock Remove-KeeperStorageItem -ModuleName Groundskeeper { }
        $result = @(Invoke-Groundskeeper -Apply -Force)
        $result.Count | Should -Be 0
        Should -Invoke Get-KeeperStorageFinding -ModuleName Groundskeeper -Times 0 -Exactly
        Should -Invoke Remove-KeeperStorageItem -ModuleName Groundskeeper -Times 0 -Exactly
    }

    It 'refuses to empty a place outside TestDrive even when the catalog sits inside it' {
        Mock Get-KeeperActiveProcessPath -ModuleName Groundskeeper { [pscustomobject]@{ Success = $true; Paths = @(); Seats = @(); Holders = @(); ProcessCount = 1; Unreadable = 0; Reduced = $false } }
        $outside = New-OutsideFolder
        try {
            $cache = Join-Path $outside 'm/p/v'
            $catalog = Join-Path $TestDrive 'outside-catalog.psd1'
            Set-Content -LiteralPath $catalog -Value "@{ Items = @(`n@{ Id='Out'; Name='Outside cache'; Group='Safe'; Platform='Any'; Mode='Contents'; Path=@('$cache'); What='Test files.'; IfGone='They come back.' }`n) }"
            InModuleScope Groundskeeper -Parameters @{ Catalog = $catalog } {
                param($Catalog)
                $found = Get-KeeperStorageFinding -CatalogPath $Catalog
                $row = @($found.Finding)[0]
                $row.CanClean | Should -BeTrue
                $result = Remove-KeeperStorageItem -Finding $row -CatalogPath $Catalog
                $result.Success | Should -BeFalse
                $result.Skipped | Should -BeTrue
                $result.Reason | Should -Be 'TestBoundary'
                $result.RemovedCount | Should -Be 0
            }
            Test-Path -LiteralPath (Join-Path $cache 'keep.bin') | Should -BeTrue
        }
        finally {
            [System.IO.Directory]::Delete($outside, $true)
        }
    }

    It 'refuses to delete a cache version folder outside TestDrive' {
        $outside = New-OutsideFolder
        try {
            $version = Join-Path $outside 'm/p/v'
            InModuleScope Groundskeeper -Parameters @{ Version = $version; Root = $outside } {
                param($Version, $Root)
                $result = Remove-KeeperCacheVersion -Path $Version -Root $Root
                $result.Success | Should -BeFalse
                $result.Reason | Should -Be 'TestBoundary'
            }
            Test-Path -LiteralPath (Join-Path $version 'keep.bin') | Should -BeTrue
        }
        finally {
            [System.IO.Directory]::Delete($outside, $true)
        }
    }

    It 'still deletes a cache version folder inside TestDrive' {
        $root = Join-Path $TestDrive 'cache-root'
        $version = Join-Path $root 'm/p/v'
        $null = New-Item -ItemType Directory -Path $version -Force
        [System.IO.File]::WriteAllBytes((Join-Path $version 'gone.bin'), [byte[]]::new(100))
        InModuleScope Groundskeeper -Parameters @{ Version = $version; Root = $root } {
            param($Version, $Root)
            $result = Remove-KeeperCacheVersion -Path $Version -Root $Root
            $result.Success | Should -BeTrue
            $result.Removed | Should -BeTrue
        }
        Test-Path -LiteralPath $version | Should -BeFalse
    }
}

Describe 'Plugin updates under a test run' {
    It 'refuses to update a plugin whose provider home is outside TestDrive' {
        Mock Get-Command -ModuleName Groundskeeper { [pscustomobject]@{ Source = '/nonexistent/provider-cli' } } -ParameterFilter { $Name -eq 'claude' }
        Mock Get-KeeperProviderPluginStatus -ModuleName Groundskeeper { }
        $plugin = [pscustomobject]@{ Id = 'tools@example'; Marketplace = 'example'; Provider = 'Claude'; Scope = 'user'; InstalledVersion = '1.0.0'; LatestVersion = '2.0.0'; Enabled = $true }
        InModuleScope Groundskeeper -Parameters @{ Plugin = $plugin; RealHome = (Join-Path $HOME '.claude') } {
            param($Plugin, $RealHome)
            $result = Invoke-KeeperProviderPluginUpdate -Plugin $Plugin -ProviderHome $RealHome -Confirm:$false
            $result.Success | Should -BeFalse
            $result.Updated | Should -BeFalse
            $result.Reason | Should -Be 'TestBoundary'
        }
        Should -Invoke Get-KeeperProviderPluginStatus -ModuleName Groundskeeper -Times 0 -Exactly
    }

    It 'refuses an Update run against the real provider homes of the shipped config' {
        Mock Get-KeeperProviderPluginStatus -ModuleName Groundskeeper {
            [pscustomobject]@{ Success = $true; Reason = $null; ExitCode = 0; Plugins = @([pscustomobject]@{ Id = 'tools@example'; Marketplace = 'example'; Provider = 'Claude'; UpdateAvailable = $true; InstalledVersion = '1.0.0'; LatestVersion = '2.0.0' }) }
        }
        Mock Invoke-KeeperProviderPluginUpdate -ModuleName Groundskeeper { }
        InModuleScope Groundskeeper {
            $result = Invoke-KeeperPluginMaintenance -Provider Claude -Update -Confirm:$false
            $result.Success | Should -BeFalse
            $result.FailureCount | Should -Be 1
        }
        Should -Invoke Invoke-KeeperProviderPluginUpdate -ModuleName Groundskeeper -Times 0 -Exactly
    }
}

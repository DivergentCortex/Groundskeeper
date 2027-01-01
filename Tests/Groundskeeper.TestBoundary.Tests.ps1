
#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the rule that a test run can only delete inside its own TestDrive.

.DESCRIPTION
    Proves the guard that every delete asks: a path inside TestDrive is allowed, any other path is
    refused, the storage cleanup refuses a catalog outside TestDrive before it scans anything, and
    the function that deletes files leaves a folder outside TestDrive untouched.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Groundskeeper.TestBoundary.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    $script:IsWindowsHost = $PSVersionTable.PSVersion.Major -lt 6 -or $IsWindows
    Remove-Module DivergentCortex.Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'DivergentCortex.Groundskeeper.psd1') -Force -ErrorAction Stop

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
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Inside = $inside; Outside = $outside; HomePath = $HOME } {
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
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Sibling = $sibling } {
            param($Sibling)
            (Test-KeeperTestBoundary -Path $Sibling).Allowed | Should -BeFalse
        }
    }

    It 'refuses a TestDrive path that passes through a symbolic link' -Skip:$script:IsWindowsHost {
        $outside = Join-Path ([System.IO.Path]::GetTempPath()) ('keeper-linked-outside-' + [guid]::NewGuid().ToString('N'))
        $link = Join-Path $TestDrive 'outside-link'
        $null = New-Item -ItemType Directory -Path $outside
        try {
            $null = New-Item -ItemType SymbolicLink -Path $link -Target $outside
            InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Link = (Join-Path $link 'new-file.bin') } {
                param($Link)
                (Test-KeeperTestBoundary -Path $Link).Allowed | Should -BeFalse
            }
        }
        finally {
            [System.IO.Directory]::Delete($outside, $true)
        }
    }
}

Describe 'Storage cleanup under a test run' {
    It 'refuses -Apply -Force on the shipped catalog before it scans or deletes anything' {
        Mock Get-KeeperStorageFinding -ModuleName DivergentCortex.Groundskeeper { }
        Mock Remove-KeeperStorageItem -ModuleName DivergentCortex.Groundskeeper { }
        $result = @(Invoke-Groundskeeper -Apply -Force)
        $result.Count | Should -Be 0
        Should -Invoke Get-KeeperStorageFinding -ModuleName DivergentCortex.Groundskeeper -Times 0 -Exactly
        Should -Invoke Remove-KeeperStorageItem -ModuleName DivergentCortex.Groundskeeper -Times 0 -Exactly
    }

    It 'refuses to empty a place outside TestDrive even when the catalog sits inside it' {
        Mock Get-KeeperActiveProcessPath -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{ Success = $true; Paths = @(); ProcessCount = 1; Unreadable = 0; Reduced = $false } }
        $outside = New-OutsideFolder
        try {
            $cache = Join-Path $outside 'm/p/v'
            $catalog = Join-Path $TestDrive 'outside-catalog.psd1'
            Set-Content -LiteralPath $catalog -Value "@{ Items = @(`n@{ Id='Out'; Name='Outside cache'; Group='Safe'; Platform='Any'; Mode='Contents'; Path=@('$cache'); What='Test files.'; IfGone='They come back.' }`n) }"
            InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Catalog = $catalog } {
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

}

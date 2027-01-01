
#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the places the catalog rules find: tool rules, child rules, name rules and marker rules.

.DESCRIPTION
    Builds a small folder tree under TestDrive and a catalog whose roots are absolute, then runs the
    finder with that tree as the scan root. Proves a folder with a valid CACHEDIR.TAG is listed as
    Safe to clean and one with a forged tag is not, a cache folder under an app root is grouped by its
    owner with the small ones folded into one line, a dependency folder is Investigate and counted once
    with the folder nested in it, a child rule makes every folder inside its root a place, a tool rule
    is found through its environment variable and can be cleaned, and a place the scan found is shown
    but never offered for removal.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Get-KeeperHitPlace.Tests.ps1 -Output Detailed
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

    $base = Join-Path $TestDrive 'rules'
    New-Payload -Folder (Join-Path $base 'config/chrome/Default/Cache') -Bytes 2097152
    New-Payload -Folder (Join-Path $base 'config/other/Cache') -Bytes 100
    New-Payload -Folder (Join-Path $base 'proj/a/node_modules/pkg') -Bytes 30000
    New-Payload -Folder (Join-Path $base 'proj/a/node_modules/pkg/node_modules/deep') -Bytes 5000
    Set-Content -LiteralPath (Join-Path $base 'proj/a/node_modules/CACHEDIR.TAG') -Value 'Signature: 8a477f597d28d172789f06886806bc55'
    New-Payload -Folder (Join-Path $base 'tools/cachey') -Bytes 2097152
    Set-Content -LiteralPath (Join-Path $base 'tools/cachey/CACHEDIR.TAG') -Value 'Signature: 8a477f597d28d172789f06886806bc55'
    New-Payload -Folder (Join-Path $base 'tools/fake') -Bytes 8000
    Set-Content -LiteralPath (Join-Path $base 'tools/fake/CACHEDIR.TAG') -Value 'Signature: not-the-signature'
    New-Payload -Folder (Join-Path $base 'models') -Bytes 4000
    New-Payload -Folder (Join-Path $base 'cachehome/hf') -Bytes 6000
    New-Payload -Folder (Join-Path $base 'cachehome/other') -Bytes 3000
    New-Payload -Folder (Join-Path $base 'toolcache') -Bytes 7000
    $script:Base = $base
    $script:Catalog = Join-Path $TestDrive 'rules.psd1'
    Set-Content -LiteralPath $script:Catalog -Value @"
@{
  Items = @(
    @{ Id = 'Models'; Name = 'Models'; Group = 'Investigate'; Mode = 'None'; Platform = 'Any'; Path = @('$base/models'); What = 'models'; IfGone = 'downloaded again' }
  )
  ToolRules = @(
    @{ Id = 'FakeTool'; Name = 'Fake tool cache'; Group = 'Safe'; Mode = 'Contents'; Kind = 'Package cache'; Command = ''; Arguments = @(); Environment = @('KEEPER_TEST_TOOL_CACHE'); Suffix = ''; What = 'tool cache'; IfGone = 'downloaded again'; Cleaner = 'faketool clean' }
  )
  NameRules = @(
    @{ Id = 'AppCache'; Name = 'App cache'; Group = 'Safe'; Mode = 'Contents'; Kind = 'App cache'; Names = @('Cache'); Roots = @('$base/config'); What = 'an app cache'; IfGone = 'rebuilt' }
    @{ Id = 'Dependencies'; Name = 'Project dependencies'; Group = 'Investigate'; Mode = 'None'; Kind = 'Project dependencies'; Names = @('node_modules'); Roots = @(); What = 'packages'; IfGone = 'install again' }
  )
  MarkerRules = @(
    @{ Id = 'Tagged'; Name = 'Tagged cache'; Group = 'Safe'; Mode = 'Contents'; Kind = 'Tagged cache'; Marker = 'CACHEDIR.TAG'; What = 'tagged'; IfGone = 'filled again' }
  )
  ChildRules = @(
    @{ Id = 'ChildCache'; Name = 'Cache folder'; Group = 'Investigate'; Mode = 'None'; Kind = 'App cache'; Roots = @('$base/cachehome'); What = 'a program cache'; IfGone = 'only the program knows' }
  )
  Review = @{ FoundPlaceMinimumBytes = 1000; SmallPlaceBytes = 1048576 }
}
"@
}

Describe 'Get-KeeperStorageFinding with rules' {
    BeforeAll {
        Mock Get-KeeperActiveProcessPath -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{ Success = $true; Paths = @(); ProcessCount = 1; Unreadable = 0; Reduced = $false } }
        $env:KEEPER_TEST_TOOL_CACHE = Join-Path $script:Base 'toolcache'
        $script:Result = InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Catalog = $script:Catalog; Base = $script:Base } {
            param($Catalog, $Base)
            Get-KeeperStorageFinding -CatalogPath $Catalog -ScanRoot $Base
        }
        $script:Row = @($script:Result.Finding)
    }
    AfterAll { Remove-Item Env:\KEEPER_TEST_TOOL_CACHE -ErrorAction SilentlyContinue }

    It 'succeeds and scans the folder it was given' {
        $script:Result.Success | Should -BeTrue
        $script:Result.Scan.RootPath | Should -Contain ([System.IO.Path]::GetFullPath($script:Base))
    }

    It 'lists a folder with a valid CACHEDIR.TAG as Safe to clean and ignores a forged tag' {
        $tagged = @($script:Row | Where-Object { $_.Kind -eq 'Tagged cache' })
        $tagged.Count | Should -Be 1
        $tagged[0].Name | Should -BeLike '*/tools/cachey' -Because 'the name says where the folder is'
        $tagged[0].Group | Should -Be 'Safe to clean'
        $tagged[0].Path | Should -Be ([System.IO.Path]::GetFullPath((Join-Path $script:Base 'tools/cachey')))
        @($script:Row | Where-Object { $_.Path -like '*tools?fake*' }).Count | Should -Be 0
    }

    It 'shows a place the scan found but never offers it for removal' {
        $tagged = @($script:Row | Where-Object { $_.Kind -eq 'Tagged cache' })[0]
        $tagged.Status | Should -Be 'Found'
        $tagged.CanClean | Should -BeFalse
    }

    It 'groups app caches by owner and folds the small ones into one line' {
        $chrome = @($script:Row | Where-Object { $_.Name -eq 'App cache (chrome)' })
        $chrome.Count | Should -Be 1
        $chrome[0].SizeBytes | Should -BeGreaterOrEqual 2097152
        $small = @($script:Row | Where-Object { $_.Name -eq 'App cache (smaller ones)' })
        $small.Count | Should -Be 1
        @($small[0].PathList).Count | Should -Be 1
    }

    It 'counts a dependency folder once with the one nested in it' {
        $deps = @($script:Row | Where-Object { $_.Kind -eq 'Project dependencies' })
        $deps.Count | Should -Be 1
        $deps[0].Group | Should -Be 'Investigate'
        @($deps[0].PathList).Count | Should -Be 1
        $deps[0].SizeBytes | Should -BeGreaterOrEqual 35000
    }

    It 'never lists a folder as Safe to clean when a rule says to investigate it, even with a valid tag' {
        $safeText = @($script:Row | Where-Object { $_.Group -eq 'Safe to clean' } | ForEach-Object { $_.PathList -join ';' }) -join ';'
        $safeText | Should -Not -BeLike '*node_modules*'
    }

    It 'makes every folder inside a child rule root a place to investigate' {
        $child = @($script:Row | Where-Object { $_.Name -like 'Cache folder (*' })
        @($child | ForEach-Object { $_.Name } | Sort-Object) | Should -Be @('Cache folder (hf)', 'Cache folder (other)')
        @($child | Where-Object { $_.Group -ne 'Investigate' }).Count | Should -Be 0
    }

    It 'finds a tool cache through its environment variable and keeps it cleanable' {
        $tool = @($script:Row | Where-Object { $_.Id -eq 'FakeTool' })
        $tool.Count | Should -Be 1
        $tool[0].Group | Should -Be 'Safe to clean'
        $tool[0].Status | Should -Be 'Ready'
        $tool[0].CanClean | Should -BeTrue
        $tool[0].Cleaner | Should -Be 'faketool clean'
    }

    It 'lists the Investigate places before the Safe ones' {
        $groups = @($script:Row | ForEach-Object { $_.Group })
        $firstSafe = [array]::IndexOf($groups, 'Safe to clean')
        $lastInvestigate = [array]::LastIndexOf($groups, 'Investigate')
        $lastInvestigate | Should -BeLessThan $firstSafe
    }
}

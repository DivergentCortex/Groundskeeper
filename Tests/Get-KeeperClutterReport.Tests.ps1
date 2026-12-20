#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the report-only Clutter rule type and Get-KeeperClutterReport.

.DESCRIPTION
    Every test runs against a fixture tree under TestDrive. The report never changes the tree;
    each test that could tempt a removal asserts the files are still there afterwards.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Get-KeeperClutterReport.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'Groundskeeper.psd1') -Force -ErrorAction Stop
    $script:NewFile = {
        param([string]$Path, [int]$Bytes, [int]$AgeDays)
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $Path) -Force
        [System.IO.File]::WriteAllBytes($Path, [byte[]]::new($Bytes))
        (Get-Item -LiteralPath $Path).LastWriteTime = (Get-Date).AddDays(-$AgeDays)
    }

    $script:LoadRule = {
        param([string]$Text)
        $configPath = Join-Path $TestDrive ('rules-' + [guid]::NewGuid().ToString('N') + '.psd1')
        [System.IO.File]::WriteAllText($configPath, $Text)
        InModuleScope Groundskeeper -Parameters @{ Path = $configPath } -ScriptBlock {
            param($Path)
            Get-KeeperRetentionRule -ConfigPath $Path
        }
    }

    $script:Report = {
        param($Rule)
        InModuleScope Groundskeeper -Parameters @{ Rule = $Rule } -ScriptBlock {
            param($Rule)
            Get-KeeperClutterReport -Rule $Rule
        }
    }
}

Describe 'Clutter rule validation' {
    It 'accepts a file rule and applies the default age' {
        $loaded = & $script:LoadRule "@{ Rules = @(@{ Name = 'Tmp'; Type = 'Clutter'; Path = '~/x'; Pattern = '*.tmp'; EntryKind = 'File' }) }"
        $loaded.Success | Should -BeTrue
        $loaded.Rules.Count | Should -Be 1
        $loaded.Rules[0].Type | Should -Be 'Clutter'
        $loaded.Rules[0].MinAgeDays | Should -Be 7
        $loaded.Rules[0].Path | Should -Be (Join-Path $HOME 'x')
    }

    It 'rejects an unknown entry kind, a missing pattern and a pattern holding a separator' {
        $text = @"
@{ Rules = @(
    @{ Name = 'BadKind'; Type = 'Clutter'; Path = '~/x'; Pattern = '*'; EntryKind = 'Socket' }
    @{ Name = 'NoPattern'; Type = 'Clutter'; Path = '~/x'; EntryKind = 'File' }
    @{ Name = 'Nested'; Type = 'Clutter'; Path = '~/x'; Pattern = 'a/b'; EntryKind = 'File' }
) }
"@
        $loaded = & $script:LoadRule $text
        $loaded.Success | Should -BeFalse
        $loaded.Rules.Count | Should -Be 0
        @($loaded.Rejected | Sort-Object) | Should -Be @('BadKind', 'Nested', 'NoPattern')
    }
}

Describe 'Get-KeeperClutterReport' {
    It 'counts every match, and reports only entries older than the minimum age as stale' {
        $root = Join-Path $TestDrive 'files'
        & $script:NewFile (Join-Path $root 'a.tmp') 100 40
        & $script:NewFile (Join-Path $root 'b.tmp') 50 40
        & $script:NewFile (Join-Path $root 'c.tmp') 10 0
        & $script:NewFile (Join-Path $root 'keep.txt') 999 40
        $rule = (& $script:LoadRule "@{ Rules = @(@{ Name = 'Tmp'; Type = 'Clutter'; Path = '$root'; Pattern = '*.tmp'; EntryKind = 'File'; MinAgeDays = 7 }) }").Rules[0]

        $report = & $script:Report $rule
        $report.Success | Should -BeTrue
        $report.Rule | Should -Be 'Tmp'
        $report.TotalEntries | Should -Be 3
        $report.StaleEntries | Should -Be 2
        $report.StaleBytes | Should -BeOfType ([long])
        $report.StaleBytes | Should -Be 150
        (Get-ChildItem -LiteralPath $root -File).Count | Should -Be 4
    }

    It 'sizes folder entries recursively and dates a folder by its newest file' {
        $root = Join-Path $TestDrive 'folders'
        & $script:NewFile (Join-Path $root 'd1/a.bin') 1000 40
        & $script:NewFile (Join-Path $root 'd2/deep/a.bin') 200 40
        & $script:NewFile (Join-Path $root 'd2/fresh.bin') 5 0
        & $script:NewFile (Join-Path $root 'd3/x/y/a.bin') 500 40
        $rule = (& $script:LoadRule "@{ Rules = @(@{ Name = 'Dirs'; Type = 'Clutter'; Path = '$root'; Pattern = '*'; EntryKind = 'Directory'; MinAgeDays = 7 }) }").Rules[0]

        $report = & $script:Report $rule
        $report.Success | Should -BeTrue
        $report.TotalEntries | Should -Be 3
        $report.StaleEntries | Should -Be 2
        $report.StaleBytes | Should -Be 1500
        (Get-ChildItem -LiteralPath $root -Directory).Count | Should -Be 3
    }

    It 'succeeds with nothing to report when the folder does not exist' {
        $rule = (& $script:LoadRule "@{ Rules = @(@{ Name = 'Gone'; Type = 'Clutter'; Path = '$(Join-Path $TestDrive 'absent')'; Pattern = '*'; EntryKind = 'File' }) }").Rules[0]
        $report = & $script:Report $rule
        $report.Success | Should -BeTrue
        $report.TotalEntries | Should -Be 0
        $report.StaleEntries | Should -Be 0
    }

    It 'protects the target of a link named in KeepTargetOf' -Skip:($IsWindows -eq $true -or $IsMacOS -eq $true) {
        $root = Join-Path $TestDrive 'downloads'
        & $script:NewFile (Join-Path $root 'tool-1') 100 90
        & $script:NewFile (Join-Path $root 'tool-2') 100 90
        & $script:NewFile (Join-Path $root 'tool-3') 100 90
        $bin = Join-Path $TestDrive 'bin'
        $null = New-Item -ItemType Directory -Path $bin -Force
        $null = New-Item -ItemType SymbolicLink -Path (Join-Path $bin 'tool') -Target (Join-Path $root 'tool-2')
        $link = Join-Path $bin 'tool'
        $rule = (& $script:LoadRule "@{ Rules = @(@{ Name = 'Tool'; Type = 'Clutter'; Path = '$root'; Pattern = 'tool-*'; EntryKind = 'File'; MinAgeDays = 30; KeepTargetOf = @('$link') }) }").Rules[0]

        $report = & $script:Report $rule
        $report.Success | Should -BeTrue
        $report.TotalEntries | Should -Be 3
        $report.ProtectedEntries | Should -Be 1
        $report.StaleEntries | Should -Be 2
        Test-Path -LiteralPath (Join-Path $root 'tool-2') | Should -BeTrue
    }

    It 'follows a chain of links to the entry it protects' -Skip:($IsWindows -eq $true -or $IsMacOS -eq $true) {
        $root = Join-Path $TestDrive 'chain-downloads'
        & $script:NewFile (Join-Path $root 'tool-1') 100 90
        & $script:NewFile (Join-Path $root 'tool-2') 100 90
        $bin = Join-Path $TestDrive 'chain-bin'
        $null = New-Item -ItemType Directory -Path $bin -Force
        $inner = Join-Path $bin 'inner'
        $outer = Join-Path $bin 'outer'
        $null = New-Item -ItemType SymbolicLink -Path $inner -Target (Join-Path $root 'tool-1')
        $null = New-Item -ItemType SymbolicLink -Path $outer -Target 'inner'
        $rule = (& $script:LoadRule "@{ Rules = @(@{ Name = 'Chain'; Type = 'Clutter'; Path = '$root'; Pattern = 'tool-*'; EntryKind = 'File'; MinAgeDays = 30; KeepTargetOf = @('$outer') }) }").Rules[0]

        $report = & $script:Report $rule
        $report.Success | Should -BeTrue
        $report.ProtectedEntries | Should -Be 1
        $report.StaleEntries | Should -Be 1
    }

    It 'treats a protecting link that does not exist as nothing to protect' {
        $root = Join-Path $TestDrive 'nolink'
        & $script:NewFile (Join-Path $root 'tool-1') 100 90
        $rule = (& $script:LoadRule "@{ Rules = @(@{ Name = 'NoLink'; Type = 'Clutter'; Path = '$root'; Pattern = 'tool-*'; EntryKind = 'File'; MinAgeDays = 30; KeepTargetOf = @('$(Join-Path $TestDrive 'absent-link')') }) }").Rules[0]

        $report = & $script:Report $rule
        $report.Success | Should -BeTrue
        $report.ProtectedEntries | Should -Be 0
        $report.StaleEntries | Should -Be 1
    }

    It 'fails closed when a protecting link cannot be resolved' -Skip:($IsWindows -eq $true -or $IsMacOS -eq $true) {
        $root = Join-Path $TestDrive 'looped'
        & $script:NewFile (Join-Path $root 'tool-1') 100 90
        $a = Join-Path $TestDrive 'loop-a'
        $b = Join-Path $TestDrive 'loop-b'
        $null = New-Item -ItemType SymbolicLink -Path $a -Target $b
        $null = New-Item -ItemType SymbolicLink -Path $b -Target $a
        $rule = (& $script:LoadRule "@{ Rules = @(@{ Name = 'Loop'; Type = 'Clutter'; Path = '$root'; Pattern = 'tool-*'; EntryKind = 'File'; MinAgeDays = 30; KeepTargetOf = @('$a') }) }").Rules[0]

        $report = & $script:Report $rule
        $report.Success | Should -BeFalse
        $report.Reason | Should -Be 'ProtectTargetUnresolved'
        $report.StaleEntries | Should -Be 0
    }
}

Describe 'Invoke-KeeperCacheRetention with a Clutter rule' {
    It 'reports the rule in ClutterChecks and removes nothing under -Remove' {
        $root = Join-Path $TestDrive 'removal'
        & $script:NewFile (Join-Path $root 'a.tmp') 100 40
        & $script:NewFile (Join-Path $root 'b.tmp') 100 40
        $configPath = Join-Path $TestDrive 'clutter-only.psd1'
        [System.IO.File]::WriteAllText($configPath, "@{ Rules = @(@{ Name = 'Tmp'; Type = 'Clutter'; Path = '$root'; Pattern = '*.tmp'; EntryKind = 'File'; MinAgeDays = 7 }) }")

        $summary = InModuleScope Groundskeeper -Parameters @{ Path = $configPath } -ScriptBlock {
            param($Path)
            Invoke-KeeperCacheRetention -ConfigPath $Path -ReturnSummary -Remove -Confirm:$false
        }
        $summary.Success | Should -BeTrue
        $summary.ExitCode | Should -Be 0
        @($summary.ClutterChecks).Count | Should -Be 1
        $summary.ClutterChecks[0].StaleEntries | Should -Be 2
        $summary.RemovedCount | Should -Be 0
        (Get-ChildItem -LiteralPath $root -File).Count | Should -Be 2
    }
}

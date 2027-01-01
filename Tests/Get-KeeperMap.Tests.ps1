
#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the storage tree: the node list, the Get-DowserMap layout and the summary.

.DESCRIPTION
    Builds a small folder tree, scans it once and proves the tree lists folders largest first, folds
    what it does not list into a line with its count and size, always lists a cleanup place however
    deep, marks cleanup places at the end of the line, draws the Get-DowserMap connectors and markers
    (or plain ASCII), and puts the totals under the tree.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Get-KeeperMap.Tests.ps1 -Output Detailed
#>

BeforeDiscovery {
    $script:OnLinux = [bool]($IsLinux)
}

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module DivergentCortex.Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'DivergentCortex.Groundskeeper.psd1') -Force -ErrorAction Stop

    function Get-ExpectedDiskBytes {
        param([string]$Path, [switch]$OwnOnly)
        if (-not $IsLinux) { return $null }
        $arguments = if ($OwnOnly) { @('-x', '-B1', '-S', $Path) } else { @('-x', '-B1', '-s', $Path) }
        Write-Log "Measuring expected bytes with du for '$Path'" -Severity Verbose
        try {
            $text = @(& du @arguments 2>&1)
            if ($LASTEXITCODE -ne 0 -or !$text.Count) {
                Write-Log "du failed for '$Path' (exit $LASTEXITCODE). $($text -join ' ')" -Severity Error
                return -1L
            }
            $bytes = [long](([string]$text[-1]) -split '\s+')[0]
            Write-Log "du measured $bytes bytes for '$Path'" -Severity Verbose
            return $bytes
        } catch {
            Write-Log "du failed for '$Path' with $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
            return -1L
        }
    }

    function New-MapFixture {
        param([string]$Base)
        foreach ($pair in @(@('p1', 4), @('p2', 3), @('p3', 2), @('p4', 1))) {
            $null = New-Item -ItemType Directory -Path (Join-Path $Base $pair[0]) -Force
            [System.IO.File]::WriteAllBytes((Join-Path $Base "$($pair[0])/data.bin"), [byte[]]::new($pair[1] * 1048576))
            [System.IO.File]::WriteAllBytes((Join-Path $Base "$($pair[0])/note.txt"), [byte[]]::new(100))
        }
        $null = New-Item -ItemType Directory -Path (Join-Path $Base 'deep/a/b/c') -Force
        [System.IO.File]::WriteAllBytes((Join-Path $Base 'deep/a/b/c/leaf.txt'), [byte[]]::new(4000))
        [System.IO.File]::WriteAllBytes((Join-Path $Base 'root.txt'), [byte[]]::new(50))
    }
}

Describe 'Format-KeeperAge' {
    It 'renders minutes, hours and days, an empty string for no timestamp and in future for a clock ahead' {
        InModuleScope DivergentCortex.Groundskeeper {
            $now = [datetime]'2026-06-15T12:00:00'
            Format-KeeperAge -Timestamp $now.AddMinutes(-42) -Now $now | Should -Be '42m ago'
            Format-KeeperAge -Timestamp $now.AddHours(-5) -Now $now | Should -Be '5h ago'
            Format-KeeperAge -Timestamp $now.AddDays(-12) -Now $now | Should -Be '12d ago'
            Format-KeeperAge -Timestamp $null -Now $now | Should -Be ''
            Format-KeeperAge -Timestamp $now.AddHours(2) -Now $now | Should -Be 'in future'
        }
    }
}

Describe 'Get-KeeperMapNode' {
    BeforeAll {
        $script:MapBase = Join-Path $TestDrive 'map-node'
        New-MapFixture -Base $script:MapBase
    }

    It 'lists folders largest first and folds the folders past Top into one line with their count and size' {
        $expectedRoll = $null
        if ($IsLinux) {
            $expectedRoll = [long]0
            foreach ($name in 'p3', 'p4', 'deep') { $expectedRoll += Get-ExpectedDiskBytes -Path (Join-Path $script:MapBase $name) }
        }
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $script:MapBase; ExpectedRoll = $expectedRoll } {
            param($Base, $ExpectedRoll)
            $scan = Get-KeeperDirectoryScan -Path $Base
            $result = Get-KeeperMapNode -Scan $scan -MaxDepth 0 -Top 2 -NameShare 0
            $result.Success | Should -BeTrue
            $folder = @($result.Node | Where-Object { $_.Kind -eq 'Folder' })
            $folder.Count | Should -Be 2
            $folder[0].Name | Should -Be 'p1'
            $folder[1].Name | Should -Be 'p2'
            $roll = @($result.Node | Where-Object { $_.Kind -eq 'FolderRollup' })
            $roll.Count | Should -Be 1
            $roll[0].Name | Should -Be '3 smaller folders'
            if ($null -ne $ExpectedRoll) { $roll[0].Bytes | Should -Be $ExpectedRoll } else { $roll[0].Bytes | Should -BeGreaterOrEqual 3149928 }
        }
    }

    It 'names every folder at or above the name share of the root even past Top' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $script:MapBase } {
            param($Base)
            $scan = Get-KeeperDirectoryScan -Path $Base
            $rootBytes = [long]$scan.FolderTotalBytes[0]
            $limit = [long][math]::Ceiling($rootBytes * 0.05)
            $expected = @(0..($scan.FolderPath.Count - 1) | Where-Object { $scan.FolderParent[$_] -eq 0 -and [long]$scan.FolderTotalBytes[$_] -ge $limit })
            $expected.Count | Should -BeGreaterThan 2
            $result = Get-KeeperMapNode -Scan $scan -MaxDepth 0 -Top 1 -NameShare 0.05
            $result.Success | Should -BeTrue
            @($result.Node | Where-Object { $_.Kind -eq 'Folder' }).Count | Should -Be $expected.Count
            foreach ($node in @($result.Node | Where-Object { $_.Kind -eq 'Folder' })) { $node.Bytes | Should -BeGreaterOrEqual $limit }
        }
    }

    It 'lists large files and folds the small files of a folder into one other-files line' {
        $expectedOther = Get-ExpectedDiskBytes -Path $script:MapBase -OwnOnly
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $script:MapBase; ExpectedOther = $expectedOther } {
            param($Base, $ExpectedOther)
            $scan = Get-KeeperDirectoryScan -Path $Base
            $result = Get-KeeperMapNode -Scan $scan -MaxDepth 1 -Top 12
            $file = @($result.Node | Where-Object { $_.Kind -eq 'File' -and $_.Name -eq 'data.bin' })
            $file.Count | Should -Be 4
            # the filesystem can use one more block than the file length
            $file[0].Bytes | Should -BeIn 4194304, 4198400
            $other = @($result.Node | Where-Object { $_.Kind -eq 'FileRollup' -and $_.Depth -eq 0 })
            $other.Count | Should -Be 1
            $other[0].Name | Should -Be '1 other file'
            if ($null -ne $ExpectedOther) { $other[0].Bytes | Should -Be $ExpectedOther } else { $other[0].Bytes | Should -BeGreaterOrEqual 50 }
        }
    }

    It 'always lists a tagged folder and the folders above it, however deep and whatever Top says' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $script:MapBase } {
            param($Base)
            $scan = Get-KeeperDirectoryScan -Path $Base
            $tagged = Join-Path $Base 'deep/a/b/c'
            $result = Get-KeeperMapNode -Scan $scan -MaxDepth 0 -Top 1 -TagByPath @{ $tagged = 'safe to clean' }
            $name = @($result.Node | Where-Object { $_.Kind -eq 'Folder' } | ForEach-Object { $_.Name })
            $name | Should -Contain 'deep'
            $name | Should -Contain 'a'
            $name | Should -Contain 'b'
            $name | Should -Contain 'c'
            @($result.Node | Where-Object { $_.Name -eq 'c' })[0].Tag | Should -Be 'safe to clean'
            @($result.Node | Where-Object { $_.Name -eq 'p1' })[0].Tag | Should -Be ''
        }
    }

    It 'marks only the last line of each level as last' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $script:MapBase } {
            param($Base)
            $scan = Get-KeeperDirectoryScan -Path $Base
            $result = Get-KeeperMapNode -Scan $scan -MaxDepth 0 -Top 12
            $top = @($result.Node | Where-Object { $_.Depth -eq 0 })
            @($top | Where-Object { $_.IsLast }).Count | Should -Be 1
            $top[-1].IsLast | Should -BeTrue
        }
    }

    It 'lists a link and does not follow it' -Skip:(-not $script:OnLinux) {
        $base = Join-Path $TestDrive 'map-link'
        New-MapFixture -Base $base
        $null = New-Item -ItemType SymbolicLink -Path (Join-Path $base 'lnk') -Target (Join-Path $base 'p1')
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $base } {
            param($Base)
            $scan = Get-KeeperDirectoryScan -Path $Base
            $result = Get-KeeperMapNode -Scan $scan -MaxDepth 1 -Top 12
            $link = @($result.Node | Where-Object { $_.Kind -eq 'Link' })
            $link.Count | Should -Be 1
            $link[0].Name | Should -Be 'lnk'
            @($result.Node | Where-Object { $_.Name -eq 'data.bin' }).Count | Should -Be 4
        }
    }

    It 'reports a root that is not in the model' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $script:MapBase } {
            param($Base)
            $scan = Get-KeeperDirectoryScan -Path $Base
            $result = Get-KeeperMapNode -Scan $scan -RootIndex 9999
            $result.Success | Should -BeFalse
            $result.Reason | Should -Be 'RootNotInModel'
        }
    }
}

Describe 'Get-KeeperMap' {
    BeforeAll {
        $script:MapBase = Join-Path $TestDrive 'map-render'
        New-MapFixture -Base $script:MapBase
    }

    It 'prints the path trunk, the Get-DowserMap connectors and markers, folder names ending in the separator and the size in brackets' {
        $expectedRoot = Get-ExpectedDiskBytes -Path $script:MapBase
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $script:MapBase; ExpectedRoot = $expectedRoot } {
            param($Base, $ExpectedRoot)
            $scan = Get-KeeperDirectoryScan -Path $Base
            $lines = @(Get-KeeperMap -Path $Base -Scan $scan -Finding @() -MaxDepth 0 -NoColor)
            $last = [string][char]0x2514 + [char]0x2500
            $branch = [string][char]0x251C + [char]0x2500
            $folder = [string][char]0x25A0
            $sep = [System.IO.Path]::DirectorySeparatorChar
            $trunk = $lines | Where-Object { $_ -match [regex]::Escape("$last $folder map-render") }
            $trunk | Should -Not -BeNullOrEmpty
            $rootText = if ($null -ne $ExpectedRoot) { [regex]::Escape((Format-KeeperSize -DataValue $ExpectedRoot)) } else { '\d+(\.\d)?[KMG]B' }
            $trunk | Should -Match "\[$rootText\]$"
            ($lines | Where-Object { $_ -match "$([regex]::Escape($branch)) $folder p1$([regex]::Escape([string]$sep)) \[4\.0MB\]$" }) | Should -Not -BeNullOrEmpty
            $lines | Where-Object { $_ -match '%' } | Should -BeNullOrEmpty
        }
    }

    It 'marks a cleanup place at the end of its line in brackets' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $script:MapBase } {
            param($Base)
            $scan = Get-KeeperDirectoryScan -Path $Base
            $finding = [pscustomobject]@{ Group = 'Safe to clean'; Path = (Join-Path $Base 'p2'); PathList = @(Join-Path $Base 'p2'); SizeBytes = 3145828; CanClean = $true }
            $other = [pscustomobject]@{ Group = 'Investigate'; Path = (Join-Path $Base 'deep/a/b/c'); PathList = @(Join-Path $Base 'deep/a/b/c'); SizeBytes = 4000; CanClean = $false }
            $lines = @(Get-KeeperMap -Path $Base -Scan $scan -Finding @($finding, $other) -MaxDepth 0 -NoColor)
            @($lines | Where-Object { $_ -match 'p2.* \[safe to clean\]$' }).Count | Should -Be 1
            @($lines | Where-Object { $_ -match ' c.* \[investigate\]$' }).Count | Should -Be 1
            @($lines | Where-Object { $_ -match '\[safe to clean\]' }).Count | Should -Be 1
        }
    }

    It 'draws plain ASCII with -Ascii and adds the count and age with -Show' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $script:MapBase } {
            param($Base)
            $scan = Get-KeeperDirectoryScan -Path $Base
            $lines = @(Get-KeeperMap -Path $Base -Scan $scan -Finding @() -MaxDepth 0 -Ascii -NoColor -Show Size, Count, Modified)
            ($lines -join "`n") | Should -Match '\\- \+ map-render'
            ($lines -join "`n") | Should -Match '\+- \+ p1.* \[4\.0MB\] \[2 files\] \[0m ago\]'
            ($lines -join "`n") | Should -Not -Match ([string][char]0x25A0)
        }
    }

    It 'adds the totals and the cleanup list totals under the tree with -EmitSummary' {
        $expectedRoot = Get-ExpectedDiskBytes -Path $script:MapBase
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $script:MapBase; ExpectedRoot = $expectedRoot } {
            param($Base, $ExpectedRoot)
            $scan = Get-KeeperDirectoryScan -Path $Base
            $finding = [pscustomobject]@{ Group = 'Safe to clean'; Path = (Join-Path $Base 'p2'); PathList = @(Join-Path $Base 'p2'); SizeBytes = 3145828; CanClean = $true }
            $lines = @(Get-KeeperMap -Path $Base -Scan $scan -Finding @($finding) -MaxDepth 0 -NoColor -EmitSummary)
            $at = [array]::IndexOf($lines, 'Summary:')
            $at | Should -BeGreaterThan 0
            $text = $lines[$at..($lines.Count - 1)] -join "`n"
            $text | Should -Match 'Folders: 9'
            $text | Should -Match 'Files: 10'
            $totalText = if ($null -ne $ExpectedRoot) { [regex]::Escape((Format-KeeperSize -DataValue $ExpectedRoot)) } else { '\d+(\.\d)?[KMG]B' }
            $text | Should -Match "Total size: $totalText"
            $text | Should -Match 'Largest folders:'
            $text | Should -Match 'Safe to clean: 3\.0MB in 1 place\(s\), 3\.0MB ready to clean'
            $text | Should -Match 'Investigate: 0B in 0 place\(s\)'
        }
    }

    It 'returns nothing and warns for a folder that does not exist' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $script:MapBase } {
            param($Base)
            $lines = @(Get-KeeperMap -Path (Join-Path $Base 'no-such-folder') -Finding @() -NoColor)
            $lines.Count | Should -Be 0
        }
    }

    It 'is reached through Get-Groundskeeper -Tree with the summary included' {
        Mock Get-KeeperActiveProcessPath -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{ Success = $true; Paths = @(); ProcessCount = 1; Unreadable = 0; Reduced = $false } }
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $script:MapBase } {
            param($Base)
            $catalog = Join-Path (Split-Path -Parent $Base) 'map-catalog.psd1'
            Set-Content -LiteralPath $catalog -Value "@{ Items = @(`n@{ Id='Cache'; Name='Test cache'; Group='Safe'; Platform='Any'; Mode='Contents'; Path=@('$(Join-Path $Base 'p2')'); What='Test files.'; IfGone='They come back.' }`n) }"
            $lines = @(Get-Groundskeeper -Tree -Path $Base -MaxDepth 0 -NoColor -CatalogPath $catalog)
            ($lines -join "`n") | Should -Match 'Summary:'
            @($lines | Where-Object { $_ -match 'p2.* \[safe to clean\]$' }).Count | Should -Be 1
        }
    }
}

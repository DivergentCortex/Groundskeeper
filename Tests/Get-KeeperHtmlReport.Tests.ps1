#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the HTML storage report written by Get-Groundskeeper -Html.

.DESCRIPTION
    Every folder and catalog here lives under TestDrive. Proves the report is one self-contained file
    that loads nothing from outside, that hostile names are encoded and cannot open a tag or an
    attribute, that only ready Safe to clean places get a checkbox, that the folders above a cleanup
    place start open, that the tree and the treemap list the folders, and that the writer refuses a
    file name that is not .html and a path outside TestDrive while a test runs.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Get-KeeperHtmlReport.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Get-Module DivergentCortex.Groundskeeper | Remove-Module -Force -ErrorAction Stop
    Import-Module (Join-Path $script:ModuleRoot 'DivergentCortex.Groundskeeper.psd1') -Force -ErrorAction Stop

    $script:Base = Join-Path $TestDrive 'html-fixture'
    foreach ($pair in @(@('p1', 4), @('p2', 3), @('p3', 2), @('p4', 1))) {
        $null = New-Item -ItemType Directory -Path (Join-Path $script:Base $pair[0]) -Force
        [System.IO.File]::WriteAllBytes((Join-Path $script:Base "$($pair[0])/data.bin"), [byte[]]::new($pair[1] * 1048576))
    }
    $null = New-Item -ItemType Directory -Path (Join-Path $script:Base 'deep/a/b/c') -Force
    [System.IO.File]::WriteAllBytes((Join-Path $script:Base 'deep/a/b/c/leaf.txt'), [byte[]]::new(4000))

    $script:Catalog = Join-Path $TestDrive 'html-catalog.psd1'
    $p1 = Join-Path $script:Base 'p1'
    $p2 = Join-Path $script:Base 'p2'
    $deep = Join-Path $script:Base 'deep/a/b/c'
    $text = @"
@{ Items = @(
    @{ Id = 'Cache'; Name = 'Evil "name" <script>alert(1)</script>'; Group = 'Safe'; Platform = 'Any'; Mode = 'Contents'; Path = @('$p2'); What = 'what <b>cache</b>'; IfGone = 'gone cache' }
    @{ Id = 'Deep'; Name = 'Deep cache'; Group = 'Safe'; Platform = 'Any'; Mode = 'Contents'; Path = @('$deep'); What = 'what deep'; IfGone = 'gone deep' }
    @{ Id = 'Models'; Name = 'Test models'; Group = 'Investigate'; Platform = 'Any'; Mode = 'None'; Path = @('$p1'); What = 'what models'; IfGone = 'gone models' }
) }
"@
    Set-Content -LiteralPath $script:Catalog -Value $text
    Mock Get-KeeperActiveProcessPath -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{ Success = $true; Paths = @(); ProcessCount = 1; Unreadable = 0; Reduced = $false } }
    $script:ExpectedRoot = $null
    if ($IsLinux) {
        $duText = @(& du -x -B1 -s $script:Base 2>&1)
        $duStatus = $LASTEXITCODE
        $duStatus | Should -Be 0 -Because "du must measure the fixture: $duText"
        $duText.Count | Should -Be 1
        $duText[0] | Should -BeOfType [string]
        $duText[0] | Should -Match '^\d+\s'
        $script:ExpectedRoot = [long](($duText[0] -split '\s+')[0])
    }
    $script:OutFile = Join-Path $TestDrive 'out/report.html'
    $script:Record = @(Get-Groundskeeper -Html -Path $script:Base -MaxDepth 0 -CatalogPath $script:Catalog -OutFile $script:OutFile)
    $script:Page = if (Test-Path -LiteralPath $script:OutFile) { Get-Content -LiteralPath $script:OutFile -Raw } else { '' }
}

Describe 'Get-Groundskeeper -Html' {
    It 'takes -Html and -OutFile' {
        $command = Get-Command Get-Groundskeeper
        $command.Parameters.ContainsKey('Html') | Should -BeTrue
        $command.Parameters.ContainsKey('OutFile') | Should -BeTrue
    }

    It 'writes the file and returns one report record that matches it' {
        $script:Record.Count | Should -Be 1
        $script:Record[0].PSObject.TypeNames | Should -Contain 'Groundskeeper.HtmlReport'
        $script:Record[0].Path | Should -Be $script:OutFile
        Test-Path -LiteralPath $script:OutFile | Should -BeTrue
        $script:Record[0].SizeBytes | Should -Be ([System.IO.FileInfo]::new($script:OutFile)).Length
        $script:Record[0].CleanupPlaces | Should -Be 3
        if ($null -ne $script:ExpectedRoot) { $script:Record[0].RootBytes | Should -Be $script:ExpectedRoot } else { $script:Record[0].RootBytes | Should -BeGreaterOrEqual 10489760 }
        $script:Record[0].Complete | Should -BeTrue
    }

    It 'is one self-contained page: one inline style, one inline script, a policy that blocks everything else, no outside address' {
        $script:Page | Should -Match '<!DOCTYPE html>'
        $script:Page | Should -Match "Content-Security-Policy"
        $script:Page | Should -Match "default-src 'none'"
        ([regex]::Matches($script:Page, '(?i)<script')).Count | Should -Be 1
        ([regex]::Matches($script:Page, '(?i)<style')).Count | Should -Be 1
        $script:Page | Should -Not -Match '(?i)https?://'
        $script:Page | Should -Not -Match '(?i)<link|<img|<iframe|@import|url\('
    }

    It 'encodes hostile names so they cannot open a tag or an attribute' {
        $script:Page | Should -Not -Match '<script>alert\(1\)'
        $script:Page | Should -Match ([regex]::Escape('Evil &quot;name&quot; &lt;script&gt;alert(1)&lt;/script&gt;'))
        $script:Page | Should -Match ([regex]::Escape('what &lt;b&gt;cache&lt;/b&gt;'))
    }

    It 'gives a checkbox only to the Safe to clean places that are ready' {
        ([regex]::Matches($script:Page, 'class="pick"')).Count | Should -Be 2
        $script:Page | Should -Match 'data-id="Cache"'
        $script:Page | Should -Match 'data-id="Deep"'
        $script:Page | Should -Not -Match 'data-id="Models"'
        $script:Page | Should -Match 'id="command"'
        $script:Page | Should -Match 'id="copy"'
    }

    It 'marks both groups and opens the folders above a cleanup place' {
        $script:Page | Should -Match '<span class="mark safe">Safe to clean</span>'
        $script:Page | Should -Match '<span class="mark call">Investigate</span>'
        ([regex]::Matches($script:Page, '<details open>')).Count | Should -Be 3
    }

    It 'lists the folders in the tree and the top level as treemap tiles, largest first' {
        $script:Page | Should -Match 'class="name" title="[^"]*p1">p1</span>'
        $script:Page.IndexOf('>p1</span>') | Should -BeLessThan $script:Page.IndexOf('>p2</span>')
        ([regex]::Matches($script:Page, 'class="tile')).Count | Should -BeGreaterOrEqual 4
        $script:Page | Should -Match 'class="treemap"'
    }

    It 'lists the drives and what the scan skipped' {
        $script:Page | Should -Match '<h2>Drives</h2>'
        $script:Page | Should -Match 'link\(s\) were counted and not followed'
        $script:Page | Should -Match 'could not be read'
    }
}

Describe 'Report size formatting' {
    It 'emits one size for every pipeline value' {
        InModuleScope DivergentCortex.Groundskeeper {
            $sizes = @(0, 1024, 2048 | Format-KeeperSize)
            $sizes.Count | Should -Be 3
            $sizes[0] | Should -Be '0B'
            $sizes[1] | Should -Be (Format-KeeperSize -DataValue 1024)
            $sizes[2] | Should -Be (Format-KeeperSize -DataValue 2048)
        }
    }
}

Describe 'Get-KeeperHtmlReport refusals' {
    It 'rejects an empty required page asset' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $script:Base; Catalog = $script:Catalog } {
            param($Base, $Catalog)
            Mock Get-Content { '   ' } -ParameterFilter { $LiteralPath -like '*report.css' }
            $target = Join-Path $TestDrive 'empty-style.html'
            $result = Get-KeeperHtmlReport -Path $Base -CatalogPath $Catalog -OutFile $target
            $result.Reason | Should -Be 'AssetUnreadable'
            Test-Path -LiteralPath $target | Should -BeFalse
        }
    }
    It 'returns WriteFailed when the report parent is a file' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $script:Base; Catalog = $script:Catalog } {
            param($Base, $Catalog)
            $parent = Join-Path $TestDrive 'blocked-parent'
            [IO.File]::WriteAllText($parent, 'fixture')
            $target = Join-Path $parent 'blocked.html'
            $result = Get-KeeperHtmlReport -Path $Base -CatalogPath $Catalog -OutFile $target
            $result.Success | Should -BeFalse
            $result.Reason | Should -Be 'WriteFailed'
            [IO.File]::ReadAllText($parent) | Should -Be 'fixture'
        }
    }
    It 'refuses a file name that is not .html or .htm and writes nothing' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $script:Base; Catalog = $script:Catalog } {
            param($Base, $Catalog)
            $target = Join-Path $TestDrive 'report.txt'
            $result = Get-KeeperHtmlReport -Path $Base -CatalogPath $Catalog -OutFile $target
            $result.Success | Should -BeFalse
            $result.Reason | Should -Be 'OutFileNotHtml'
            Test-Path -LiteralPath $target | Should -BeFalse
        }
    }

    It 'refuses a path outside TestDrive while a test runs and writes nothing' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $script:Base; Catalog = $script:Catalog } {
            param($Base, $Catalog)
            $target = Join-Path ([System.IO.Path]::GetTempPath()) 'keeper-html-must-not-exist.html'
            $result = Get-KeeperHtmlReport -Path $Base -CatalogPath $Catalog -OutFile $target
            $result.Success | Should -BeFalse
            $result.Reason | Should -Be 'TestBoundary'
            Test-Path -LiteralPath $target | Should -BeFalse
        }
    }

    It 'reports a folder that does not exist without writing a file' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $script:Base; Catalog = $script:Catalog } {
            param($Base, $Catalog)
            $target = Join-Path $TestDrive 'missing.html'
            $result = Get-KeeperHtmlReport -Path (Join-Path $Base 'no-such-folder') -CatalogPath $Catalog -OutFile $target -Finding @()
            $result.Success | Should -BeFalse
            $result.Reason | Should -Be 'RootMissing'
            Test-Path -LiteralPath $target | Should -BeFalse
        }
    }
}

Describe 'Report folder setting' {
    It 'writes the default report into the folder named in the settings, creates it and prints where it is' {
        $folder = Join-Path $TestDrive 'reports-default'
        $settings = Join-Path $TestDrive 'settings-default.psd1'
        Set-Content -LiteralPath $settings -Value "@{ ReportFolder = '$folder' }"
        $out = @(Get-Groundskeeper -Html -Path $script:Base -MaxDepth 0 -CatalogPath $script:Catalog -SettingsPath $settings 6>&1)
        $record = @($out | Where-Object { $_.PSObject.TypeNames -contains 'Groundskeeper.HtmlReport' })
        $record.Count | Should -Be 1
        Test-Path -LiteralPath $folder -PathType Container | Should -BeTrue
        (Split-Path -Parent $record[0].Path) | Should -Be $folder
        (Split-Path -Leaf $record[0].Path) | Should -Match '^Groundskeeper-\d{8}-\d{6}\.html$'
        Test-Path -LiteralPath $record[0].Path | Should -BeTrue
        $message = @($out | Where-Object { $_ -is [System.Management.Automation.InformationRecord] } | ForEach-Object { [string]$_.MessageData })
        $message | Should -Contain "Report saved to: $($record[0].Path)"
    }

    It 'keeps -OutFile ahead of the setting' {
        $folder = Join-Path $TestDrive 'reports-ignored'
        $settings = Join-Path $TestDrive 'settings-ignored.psd1'
        Set-Content -LiteralPath $settings -Value "@{ ReportFolder = '$folder' }"
        $target = Join-Path $TestDrive 'chosen/own.html'
        $record = @(Get-Groundskeeper -Html -Path $script:Base -MaxDepth 0 -CatalogPath $script:Catalog -SettingsPath $settings -OutFile $target 6>$null)
        $record[0].Path | Should -Be $target
        Test-Path -LiteralPath $folder | Should -BeFalse
    }

    It 'ships reports as the default folder and falls back to it for a missing or invalid file' {
        InModuleScope DivergentCortex.Groundskeeper {
            $shipped = Get-KeeperSetting
            $shipped.Success | Should -BeTrue
            $shipped.Source | Should -Be 'File'
            $shipped.Setting.ReportFolder | Should -Be 'reports'
            $missing = Get-KeeperSetting -SettingsPath (Join-Path $TestDrive 'no-settings.psd1')
            $missing.Source | Should -Be 'Default'
            $missing.Setting.ReportFolder | Should -Be 'reports'
            $bad = Join-Path $TestDrive 'bad-settings.psd1'
            Set-Content -LiteralPath $bad -Value '@{ ReportFolder = 5 }'
            $invalid = Get-KeeperSetting -SettingsPath $bad
            $invalid.Success | Should -BeFalse
            $invalid.Reason | Should -Be 'SettingInvalid'
            $invalid.Setting.ReportFolder | Should -Be 'reports'
        }
    }

    It 'resolves a relative folder under the module folder, where a test run may not write' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $script:Base; Catalog = $script:Catalog } {
            param($Base, $Catalog)
            $settings = Join-Path $TestDrive 'settings-relative.psd1'
            Set-Content -LiteralPath $settings -Value "@{ ReportFolder = 'reports' }"
            $result = Get-KeeperHtmlReport -Path $Base -CatalogPath $Catalog -SettingsPath $settings
            $result.Success | Should -BeFalse
            $result.Reason | Should -Be 'TestBoundary'
        }
    }
}

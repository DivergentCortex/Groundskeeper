
#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the cache version status and reason, and for the plan rows they describe.

.DESCRIPTION
    A cached version is a removal candidate, the current installed version, or protected. The
    reason names who protects it, including the seat agent id and process id for a running seat,
    and says only what the rule observed: a seat inferred from its start time may have the version
    in use, and a process holding a file has it in use. The plan tests build a small cache tree
    under the temp folder with an orphan marker folder and a retired plugin.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Get-KeeperCacheVersionStatus.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'Groundskeeper.psd1') -Force -ErrorAction Stop
    $script:Work = Join-Path ([System.IO.Path]::GetTempPath()) ("keeperstatus_" + [guid]::NewGuid().ToString('N'))
    $cache = Join-Path $script:Work 'cache'
    foreach ($relative in 'mk/plugA/1.0.1', 'mk/plugA/1.0.2', 'mk/plugA/1.0.3', 'mk/plugA/1.0.9', 'mk/old/1.0.1', 'mk/old/local') {
        $null = New-Item -ItemType Directory -Path (Join-Path $cache $relative) -Force
    }
    foreach ($relative in 'mk/plugA/1.0.1', 'mk/plugA/1.0.2', 'mk/plugA/1.0.3', 'mk/old/1.0.1', 'mk/old/local') {
        [System.IO.File]::WriteAllText((Join-Path (Join-Path $cache $relative) 'plugin.json'), '{}')
    }
    [System.IO.File]::WriteAllText((Join-Path $cache 'mk/plugA/1.0.9/.orphaned_at'), '1700000000000')
    $script:Cache = $cache
}

AfterAll {
    if ($script:Work -and (Test-Path -LiteralPath $script:Work)) {
        Remove-Item -LiteralPath $script:Work -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Describe 'Get-KeeperCacheVersionStatus' {
    It 'marks a stale version as a removal candidate' {
        InModuleScope Groundskeeper {
            $row = [pscustomobject]@{ Decision = 'Remove'; Reasons = @(); Holders = @() }
            $result = Get-KeeperCacheVersionStatus -Row $row
            $result.Status | Should -Be 'Removal candidate'
            $result.Reason | Should -Match 'not installed'
        }
    }

    It 'calls the installed version current' {
        InModuleScope Groundskeeper {
            $row = [pscustomobject]@{ Decision = 'Keep'; Reasons = @('Installed', 'Newest'); Holders = @() }
            $result = Get-KeeperCacheVersionStatus -Row $row
            $result.Status | Should -Be 'Current'
            $result.Reason | Should -Match 'current installed version'
        }
    }

    It 'names the seat and process that hold a version' {
        InModuleScope Groundskeeper {
            $row = [pscustomobject]@{ Decision = 'Keep'; Reasons = @('InUse'); Holders = @('seat example-agent pid 4242') }
            $result = Get-KeeperCacheVersionStatus -Row $row
            $result.Status | Should -Be 'Protected'
            $result.Reason | Should -Be 'in use by seat example-agent pid 4242'
        }
    }

    It 'names a running process even when it has no seat identity' {
        InModuleScope Groundskeeper {
            $row = [pscustomobject]@{ Decision = 'Keep'; Reasons = @('InUse'); Holders = @('node pid 77') }
            (Get-KeeperCacheVersionStatus -Row $row).Reason | Should -Be 'in use by node pid 77'
        }
    }

    It 'joins several protectors in one reason' {
        InModuleScope Groundskeeper {
            $row = [pscustomobject]@{ Decision = 'Keep'; Reasons = @('Newest', 'InUse'); Holders = @('seat a pid 1') }
            (Get-KeeperCacheVersionStatus -Row $row).Reason | Should -Be 'one of the newest versions the rule keeps; in use by seat a pid 1'
        }
    }

    It 'says a seat inferred from its start time may have the version, and claims no load' {
        InModuleScope Groundskeeper {
            $row = [pscustomobject]@{ Decision = 'Keep'; Reasons = @('InUseByStart'); Holders = @('seat a pid 1', 'seat b pid 2') }
            $reason = (Get-KeeperCacheVersionStatus -Row $row).Reason
            $reason | Should -Match '^may be in use: seat a pid 1, seat b pid 2 started while this version was the newest or the one before it'
            $reason | Should -Not -Match 'loaded at start'
        }
    }

    It 'says what an orphan marker folder is' {
        InModuleScope Groundskeeper {
            $row = [pscustomobject]@{ Decision = 'Remove'; Reasons = @('StaleVersion'); Holders = @(); OrphanOnly = $true; Retired = $false }
            $result = Get-KeeperCacheVersionStatus -Row $row
            $result.Status | Should -Be 'Removal candidate'
            $result.Reason | Should -Match 'orphaned'
            $result.Reason | Should -Match 'not a real install'
        }
    }

    It 'labels a retired plugin as a candidate and, while held, as kept only for its protector' {
        InModuleScope Groundskeeper {
            $candidate = [pscustomobject]@{ Decision = 'Remove'; Reasons = @('StaleVersion'); Holders = @(); OrphanOnly = $false; Retired = $true }
            (Get-KeeperCacheVersionStatus -Row $candidate).Reason | Should -Match '^retired plugin: no longer published'
            $held = [pscustomobject]@{ Decision = 'Keep'; Reasons = @('InUse'); Holders = @('codex pid 9 (no seat id in its environment)'); OrphanOnly = $false; Retired = $true }
            $result = Get-KeeperCacheVersionStatus -Row $held
            $result.Status | Should -Be 'Protected'
            $result.Reason | Should -Be 'retired plugin, kept only because: in use by codex pid 9 (no seat id in its environment)'
        }
    }
}

Describe 'Get-KeeperCacheVersionPlan orphan and retired rows' {
    BeforeAll {
        $script:Plan = InModuleScope Groundskeeper -Parameters @{ Cache = $script:Cache } -ScriptBlock {
            param($Cache)
            $rule = [pscustomobject]@{
                Name = 'Fixture'; Root = $Cache; Marketplaces = @('mk'); Plugins = @('plugA', 'old'); DynamicDiscovery = $false
                IncludeMarketplaces = @(); ExcludeMarketplaces = @(); KeepNewest = 2; SeatProcessNames = @(); RetiredPlugins = @('old')
            }
            Get-KeeperCacheVersionPlan -Rule $rule -InstalledPath @() -InstalledKnown $true -ProcessPath @() -ProcessKnown $true
        }
        $script:Rows = @($script:Plan.Rows)
    }

    It 'reads every version folder' {
        $script:Plan.Success | Should -BeTrue
        $script:Rows.Count | Should -Be 6
    }

    It 'flags a folder holding only the orphan marker and gives it no Newest slot' {
        $orphan = $script:Rows | Where-Object { $_.Plugin -eq 'plugA' -and $_.Version -eq '1.0.9' }
        $orphan.OrphanOnly | Should -BeTrue
        $orphan.Decision | Should -Be 'Remove'
        @($script:Rows | Where-Object { $_.Plugin -eq 'plugA' -and $_.Reasons -contains 'Newest' } | ForEach-Object { $_.Version } | Sort-Object) | Should -Be @('1.0.2', '1.0.3')
    }

    It 'makes every version of a retired plugin a candidate, including one with no numeric order' {
        $retired = @($script:Rows | Where-Object { $_.Plugin -eq 'old' })
        $retired.Count | Should -Be 2
        @($retired | Where-Object { $_.Retired }).Count | Should -Be 2
        @($retired | Where-Object { $_.Decision -eq 'Remove' }).Count | Should -Be 2
    }

    It 'keeps a retired plugin version while a process holds it and names the holder without a seat id' {
        $held = InModuleScope Groundskeeper -Parameters @{ Cache = $script:Cache } -ScriptBlock {
            param($Cache)
            $rule = [pscustomobject]@{
                Name = 'Fixture'; Root = $Cache; Marketplaces = @('mk'); Plugins = @('old'); DynamicDiscovery = $false
                IncludeMarketplaces = @(); ExcludeMarketplaces = @(); KeepNewest = 2; SeatProcessNames = @(); RetiredPlugins = @('old')
            }
            $path = Join-Path $Cache 'mk/old/local/plugin.json'
            $holder = [pscustomobject]@{ ProcessId = '42'; ProgramName = 'codex'; AgentId = $null; Path = $path }
            Get-KeeperCacheVersionPlan -Rule $rule -InstalledPath @() -InstalledKnown $true -ProcessPath @($path) -ProcessKnown $true -Holder @($holder)
        }
        $row = $held.Rows | Where-Object { $_.Version -eq 'local' }
        $row.Decision | Should -Be 'Keep'
        $row.Reasons | Should -Contain 'InUse'
        @($row.Holders) | Should -Be @('codex pid 42 (no seat id in its environment)')
    }
}

Describe 'Get-KeeperCacheVersionPlan retired plugin matching' -Skip:(-not ($IsWindows -eq $false -and $IsMacOS -ne $true)) {
    BeforeAll {
        $script:CaseCache = Join-Path $script:Work 'casecache'
        foreach ($relative in 'mk/myelindrite/2026.12.13.10497', 'mk/MyelinDrite/local', 'mk/career/2026.11.29.841') {
            $null = New-Item -ItemType Directory -Path (Join-Path $script:CaseCache $relative) -Force
            [System.IO.File]::WriteAllText((Join-Path (Join-Path $script:CaseCache $relative) 'plugin.json'), '{}')
        }
    }

    It 'retires only the exact-case name when a plugin differing only in case is live' {
        $plan = InModuleScope Groundskeeper -Parameters @{ Cache = $script:CaseCache } -ScriptBlock {
            param($Cache)
            $rule = [pscustomobject]@{
                Name = 'CaseFixture'; Root = $Cache; Marketplaces = @('mk'); Plugins = @('myelindrite', 'MyelinDrite', 'career'); DynamicDiscovery = $false
                IncludeMarketplaces = @(); ExcludeMarketplaces = @(); KeepNewest = 2; SeatProcessNames = @(); RetiredPlugins = @('MyelinDrite')
            }
            Get-KeeperCacheVersionPlan -Rule $rule -InstalledPath @() -InstalledKnown $true -ProcessPath @() -ProcessKnown $true
        }
        $live = $plan.Rows | Where-Object { $_.Plugin -ceq 'myelindrite' }
        $live.Retired | Should -BeFalse
        $live.Decision | Should -Be 'Keep'
        $live.Reasons | Should -Contain 'Newest'
        $retired = $plan.Rows | Where-Object { $_.Plugin -ceq 'MyelinDrite' }
        $retired.Retired | Should -BeTrue
        $retired.Decision | Should -Be 'Remove'
    }

    It 'keeps an installed version even when its plugin name is listed as retired' {
        $plan = InModuleScope Groundskeeper -Parameters @{ Cache = $script:CaseCache } -ScriptBlock {
            param($Cache)
            $rule = [pscustomobject]@{
                Name = 'CaseFixture'; Root = $Cache; Marketplaces = @('mk'); Plugins = @('career'); DynamicDiscovery = $false
                IncludeMarketplaces = @(); ExcludeMarketplaces = @(); KeepNewest = 2; SeatProcessNames = @(); RetiredPlugins = @('career')
            }
            Get-KeeperCacheVersionPlan -Rule $rule -InstalledPath @((Join-Path $Cache 'mk/career/2026.11.29.841')) -InstalledKnown $true -ProcessPath @() -ProcessKnown $true
        }
        $row = $plan.Rows | Where-Object { $_.Plugin -eq 'career' }
        $row.Retired | Should -BeTrue
        $row.Decision | Should -Be 'Keep'
        $row.Reasons | Should -Contain 'Installed'
    }
}

Describe 'Get-KeeperCodexInstalledCachePath' -Skip:(-not ($IsWindows -eq $false -and $IsMacOS -ne $true)) {
    BeforeAll {
        $script:PriorPath = $env:PATH
        $script:FakeCodex = {
            param($Work, $Name, $Body)
            $folder = Join-Path $Work $Name
            $null = New-Item -ItemType Directory -Path $folder -Force
            $file = Join-Path $folder 'codex'
            [System.IO.File]::WriteAllText($file, "#!/bin/sh`n$Body`n")
            [System.IO.File]::SetUnixFileMode($file, [System.IO.UnixFileMode]'UserRead, UserWrite, UserExecute')
            $folder
        }
        $script:Rule = [pscustomobject]@{ Name = 'CodexFixture'; Root = '/cache'; IncludeMarketplaces = @('mk'); ExcludeMarketplaces = @() }
    }

    AfterEach {
        $env:PATH = $script:PriorPath
    }

    It 'builds the cache folder of each installed plugin with the name and version exactly as Codex reports them' {
        $json = '{"installed":[{"installed":true,"name":"myelindrite","marketplaceName":"mk","version":"2.0"},{"installed":true,"name":"MyelinDrite","marketplaceName":"other","version":"9"},{"installed":false,"name":"gone","marketplaceName":"mk","version":"1"}]}'
        $folder = & $script:FakeCodex $script:Work 'okcodex' "echo '$json'"
        $env:PATH = $folder + [System.IO.Path]::PathSeparator + $script:PriorPath
        $result = InModuleScope Groundskeeper -Parameters @{ Rule = $script:Rule } -ScriptBlock { param($Rule) Get-KeeperCodexInstalledCachePath -Rule $Rule }
        $result.Success | Should -BeTrue
        @($result.Paths) | Should -Be @('/cache/mk/myelindrite/2.0')
    }

    It 'fails closed when the inventory call fails' {
        $folder = & $script:FakeCodex $script:Work 'failcodex' 'exit 3'
        $env:PATH = $folder + [System.IO.Path]::PathSeparator + $script:PriorPath
        $result = InModuleScope Groundskeeper -Parameters @{ Rule = $script:Rule } -ScriptBlock { param($Rule) Get-KeeperCodexInstalledCachePath -Rule $Rule }
        $result.Success | Should -BeFalse
        $result.Reason | Should -Be 'InstalledInventoryUnavailable'
    }

    It 'fails closed when no installed plugin is in the rule marketplaces' {
        $folder = & $script:FakeCodex $script:Work 'emptycodex' 'echo ''{"installed":[]}'''
        $env:PATH = $folder + [System.IO.Path]::PathSeparator + $script:PriorPath
        $result = InModuleScope Groundskeeper -Parameters @{ Rule = $script:Rule } -ScriptBlock { param($Rule) Get-KeeperCodexInstalledCachePath -Rule $Rule }
        $result.Success | Should -BeFalse
        $result.Reason | Should -Be 'InstalledInventoryEmpty'
    }
}

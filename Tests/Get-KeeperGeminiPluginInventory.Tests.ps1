#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the Gemini plugin reader and the staged-copy check.

.DESCRIPTION
    The reader reports what the Antigravity CLI lists, compares each manifest version with the
    registered marketplace source, marks built-in plugins, and returns folders the CLI does not
    list as unloaded copies. The CLI answer is mocked; every folder and manifest is real.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Get-KeeperGeminiPluginInventory.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'Groundskeeper.psd1') -Force -ErrorAction Stop

    $script:Write = {
        param([string]$Folder, [string]$Manifest, [string]$Json)
        $dir = Join-Path $TestDrive $Folder
        $null = New-Item -ItemType Directory -Path (Join-Path $dir (Split-Path -Parent $Manifest)) -Force
        [System.IO.File]::WriteAllText((Join-Path $dir $Manifest), $Json)
    }
    $script:MarketRoot = Join-Path $TestDrive 'market'
    & $script:Write 'market/.claude-plugin' 'marketplace.json' (@{
        name = 'mk'
        plugins = @(
            @{ name = 'current'; source = './plugins/current' }
            @{ name = 'unversioned'; source = './plugins/unversioned' }
            @{ name = 'contentok'; source = './plugins/contentok' }
            @{ name = 'contentbad'; source = './plugins/contentbad' }
            @{ name = 'staged'; source = './staged/staged' }
        )
    } | ConvertTo-Json -Depth 5)
    foreach ($name in 'contentok', 'contentbad') {
        & $script:Write "market/plugins/$name" '.claude-plugin/plugin.json' "{`"name`":`"$name`",`"version`":`"4.0.0`"}"
        & $script:Write "market/plugins/$name" 'skills/one/SKILL.md' 'source skill'
        & $script:Write "market/plugins/$name" '.mcp.json' '{"mcpServers":{}}'
        & $script:Write "market/plugins/$name" 'skills/one/.remember/note.md' 'skipped note'
    }
    foreach ($name in 'contentok', 'contentbad') {
        & $script:Write "gemini/config/plugins/$name" 'plugin.json' "{`"name`":`"$name`"}"
        & $script:Write "gemini/config/plugins/$name" '.mcp.json' '{"mcpServers":{}}'
        & $script:Write "gemini/config/plugins/$name" 'skills/added-by-installer/SKILL.md' 'installer output'
    }
    & $script:Write 'gemini/config/plugins/contentok' 'skills/one/SKILL.md' 'source skill'
    & $script:Write 'gemini/config/plugins/contentbad' 'skills/one/SKILL.md' 'an older skill'
    & $script:Write 'market/plugins/current' '.claude-plugin/plugin.json' '{"name":"current","version":"1.0.0"}'
    & $script:Write 'market/plugins/unversioned' '.claude-plugin/plugin.json' '{"name":"unversioned","version":"2.0.0"}'
    & $script:Write 'market/plugins/staged' '.claude-plugin/plugin.json' '{"name":"staged","version":"3.5.0"}'
    & $script:Write 'market/staged/staged' '.claude-plugin/plugin.json' '{"name":"staged","version":"3.0.0"}'

    $script:PluginRoot = Join-Path $TestDrive 'gemini/config/plugins'
    & $script:Write 'gemini/config/plugins/current' 'plugin.json' '{"name":"current","version":"1.0.0"}'
    & $script:Write 'gemini/config/plugins/unversioned' 'plugin.json' '{"name":"unversioned"}'
    & $script:Write 'gemini/config/plugins/local-only' 'plugin.json' '{"name":"local-only","version":"0.1.0"}'
    & $script:Write 'gemini/config/plugins/old' 'plugin.json' '{"name":"old"}'
    & $script:Write 'gemini/config/plugins/current.stale-snapshot' 'plugin.json' '{"name":"current"}'
    $null = New-Item -ItemType Directory -Path (Join-Path $TestDrive 'gemini/config/plugins/no-manifest') -Force
    $null = New-Item -ItemType Directory -Path (Join-Path $TestDrive 'gemini/antigravity-cli/builtin/plugins/swarm') -Force

    $script:Listed = foreach ($name in 'current', 'unversioned', 'contentok', 'contentbad', 'local-only') {
        [pscustomobject]@{ name = $name; enabled = $true; source = 'claude-code'; path = (Join-Path $script:PluginRoot $name) }
    }
    $script:Inventory = InModuleScope Groundskeeper -Parameters @{ Root = $script:PluginRoot; Home = (Join-Path $TestDrive 'gemini'); Market = $script:MarketRoot; Listed = $script:Listed } -ScriptBlock {
        param($Root, $Home, $Market, $Listed)
        Mock Get-KeeperAntigravityPluginList -MockWith ({ [pscustomobject]@{ Success = $true; Plugins = @($Listed); Reason = $null; Message = $null; ExitCode = 0 } }.GetNewClosure())
        $registered = [pscustomobject]@{ Provider = 'Claude'; Name = 'mk'; Root = $Market }
        Get-KeeperGeminiPluginInventory -PluginRoot $Root -ProviderHome $Home -RegisteredMarketplace @($registered)
    }
}

Describe 'Get-KeeperGeminiPluginInventory' {
    It 'lists what the CLI reports plus the built-in plugins' {
        $script:Inventory.Success | Should -BeTrue
        @($script:Inventory.Plugins.Plugin | Sort-Object) | Should -Be @('contentbad', 'contentok', 'current', 'local-only', 'swarm', 'unversioned')
    }

    It 'reports a copy at its source version as current with the marketplace named' {
        $row = $script:Inventory.Plugins | Where-Object Plugin -eq 'current'
        $row.InstalledVersion | Should -Be '1.0.0'
        $row.LatestVersion | Should -Be '1.0.0'
        $row.Marketplace | Should -Be 'mk'
        $row.UpdateAvailable | Should -BeFalse
    }

    It 'reports a copy with no version, whose source has one and nothing to compare, as stale' {
        $row = $script:Inventory.Plugins | Where-Object Plugin -eq 'unversioned'
        $row.InstalledVersion | Should -BeNullOrEmpty
        $row.LatestVersion | Should -Be '2.0.0'
        $row.UpdateAvailable | Should -BeTrue
        $row.VersionReason | Should -Be 'NoComparableContent'
    }

    It 'verifies an unversioned copy by content, ignoring files the installer added and notes folders' {
        $row = $script:Inventory.Plugins | Where-Object Plugin -eq 'contentok'
        $row.InstalledVersion | Should -Be '4.0.0'
        $row.LatestVersion | Should -Be '4.0.0'
        $row.UpdateAvailable | Should -BeFalse
        $row.VersionReason | Should -Be 'ContentMatchesSource'
    }

    It 'reports an unversioned copy whose content differs from its source as stale' {
        $row = $script:Inventory.Plugins | Where-Object Plugin -eq 'contentbad'
        $row.InstalledVersion | Should -BeNullOrEmpty
        $row.UpdateAvailable | Should -BeTrue
        $row.VersionReason | Should -Be 'ContentDiffersFromSource'
    }

    It 'keeps a plugin no marketplace lists as a provider-local copy' {
        $row = $script:Inventory.Plugins | Where-Object Plugin -eq 'local-only'
        $row.Lifecycle | Should -Be 'Provider-local copy'
        $row.LatestVersion | Should -BeNullOrEmpty
    }

    It 'marks swarm as built in with no version' {
        $row = $script:Inventory.Plugins | Where-Object Plugin -eq 'swarm'
        $row.Lifecycle | Should -Be 'Built in'
        $row.Scope | Should -Be 'built-in'
        $row.InstalledVersion | Should -BeNullOrEmpty
    }

    It 'returns folders the CLI does not list as unloaded copies and leaves snapshots to the clutter rule' {
        @($script:Inventory.UnloadedCopies.Name | Sort-Object) | Should -Be @('no-manifest', 'old')
        ($script:Inventory.UnloadedCopies | Where-Object Name -eq 'old').Reason | Should -Be 'NotListedByAntigravity'
        ($script:Inventory.UnloadedCopies | Where-Object Name -eq 'no-manifest').Reason | Should -Be 'NoRootPluginJson'
    }

    It 'fails with the CLI reason when the plugin list cannot be read' {
        $result = InModuleScope Groundskeeper -Parameters @{ Root = $script:PluginRoot } -ScriptBlock {
            param($Root)
            Mock Get-KeeperAntigravityPluginList -MockWith { [pscustomobject]@{ Success = $false; Plugins = @(); Reason = 'AntigravityCliMissing'; Message = 'missing'; ExitCode = 2 } }
            Get-KeeperGeminiPluginInventory -PluginRoot $Root
        }
        $result.Success | Should -BeFalse
        $result.Reason | Should -Be 'AntigravityCliMissing'
    }

    It 'succeeds with no plugins when there is no plugin root and no built-in folder' {
        $result = InModuleScope Groundskeeper -Parameters @{ Root = (Join-Path $TestDrive 'absent') } -ScriptBlock {
            param($Root)
            Get-KeeperGeminiPluginInventory -PluginRoot $Root
        }
        $result.Success | Should -BeTrue
        @($result.Plugins).Count | Should -Be 0
    }
}

Describe 'Get-KeeperRegisteredPluginVersion staged copies' {
    It 'delivers the staged version and marks the staged copy stale when its source is newer' {
        $result = InModuleScope Groundskeeper -Parameters @{ Market = $script:MarketRoot } -ScriptBlock {
            param($Market)
            $registered = [pscustomobject]@{ Provider = 'Claude'; Name = 'mk'; Root = $Market }
            Get-KeeperRegisteredPluginVersion -Marketplace $registered -Plugin 'staged' -Provider Claude -Catalogs @{}
        }
        $result.Version | Should -Be '3.0.0'
        $result.SourceVersion | Should -Be '3.5.0'
        $result.StagedCopyStale | Should -BeTrue
        $result.Reason | Should -Be 'StagedCopyBehindSource'
    }

    It 'does not mark a plugin served from its own source folder' {
        $result = InModuleScope Groundskeeper -Parameters @{ Market = $script:MarketRoot } -ScriptBlock {
            param($Market)
            $registered = [pscustomobject]@{ Provider = 'Claude'; Name = 'mk'; Root = $Market }
            Get-KeeperRegisteredPluginVersion -Marketplace $registered -Plugin 'current' -Provider Claude -Catalogs @{}
        }
        $result.Version | Should -Be '1.0.0'
        $result.StagedCopyStale | Should -BeFalse
        $result.Reason | Should -Be 'RegisteredSourceManifest'
    }
}

#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the Gemini installed-plugin reader.

.DESCRIPTION
    Gemini keeps each plugin as a directory copy under its plugin root and records no catalog or
    version authority, so the reader lists those directories and never proposes an update.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Get-KeeperGeminiPluginInventory.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'Groundskeeper.psd1') -Force -ErrorAction Stop

    $script:PluginRoot = Join-Path $TestDrive 'gemini-plugins'
    $script:NewPlugin = {
        param([string]$Folder, [string]$Manifest, [string]$Json)
        $dir = Join-Path $script:PluginRoot $Folder
        $null = New-Item -ItemType Directory -Path (Join-Path $dir (Split-Path -Parent $Manifest)) -Force
        [System.IO.File]::WriteAllText((Join-Path $dir $Manifest), $Json)
    }
    & $script:NewPlugin 'alpha' '.claude-plugin/plugin.json' '{"name":"alpha","version":"1.2.3"}'
    & $script:NewPlugin 'beta' 'plugin.json' '{"name":"beta"}'
    & $script:NewPlugin 'beta.stale-snapshot' '.claude-plugin/plugin.json' '{"name":"beta"}'
    & $script:NewPlugin 'broken' 'plugin.json' '{ not json'
    $null = New-Item -ItemType Directory -Path (Join-Path $script:PluginRoot 'no-manifest') -Force

    $script:Inventory = InModuleScope Groundskeeper -Parameters @{ Root = $script:PluginRoot } -ScriptBlock {
        param($Root)
        Get-KeeperGeminiPluginInventory -PluginRoot $Root
    }
}

Describe 'Get-KeeperGeminiPluginInventory' {
    It 'lists each plugin directory that has a manifest and skips the rest' {
        $script:Inventory.Success | Should -BeTrue
        $script:Inventory.Provider | Should -Be 'Gemini'
        @($script:Inventory.Plugins.Plugin | Sort-Object) | Should -Be @('alpha', 'beta', 'beta.stale-snapshot', 'broken')
    }

    It 'records the manifest version only when the manifest carries one' {
        ($script:Inventory.Plugins | Where-Object Plugin -eq 'alpha').InstalledVersion | Should -Be '1.2.3'
        ($script:Inventory.Plugins | Where-Object Plugin -eq 'beta').InstalledVersion | Should -BeNullOrEmpty
    }

    It 'never claims a latest version or an update' {
        foreach ($row in $script:Inventory.Plugins) {
            $row.LatestVersion | Should -BeNullOrEmpty
            $row.LatestVersionVerified | Should -BeFalse
            $row.UpdateAvailable | Should -BeFalse
            $row.Managed | Should -BeFalse
            $row.Provider | Should -Be 'Gemini'
        }
    }

    It 'labels a copy whose manifest name differs from its folder as a duplicate' {
        ($script:Inventory.Plugins | Where-Object Plugin -eq 'beta.stale-snapshot').Lifecycle | Should -Be 'Duplicate copy'
        ($script:Inventory.Plugins | Where-Object Plugin -eq 'beta').Lifecycle | Should -Be 'Provider-local copy'
    }

    It 'keeps an unreadable manifest visible with its reason' {
        $broken = $script:Inventory.Plugins | Where-Object Plugin -eq 'broken'
        $broken.VersionReason | Should -Be 'ManifestInvalid'
        $broken.InstalledVersion | Should -BeNullOrEmpty
    }

    It 'succeeds with no plugins when the plugin root does not exist' {
        $result = InModuleScope Groundskeeper -Parameters @{ Root = (Join-Path $TestDrive 'absent') } -ScriptBlock {
            param($Root)
            Get-KeeperGeminiPluginInventory -PluginRoot $Root
        }
        $result.Success | Should -BeTrue
        @($result.Plugins).Count | Should -Be 0
    }
}

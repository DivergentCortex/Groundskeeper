#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the Grok installed-plugin reader.

.DESCRIPTION
    The reader runs the provider's own installed-plugin listing from the provider home and maps
    what it returns. A fixture script placed at <home>/bin/grok stands in for the program, so
    nothing real is queried.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Get-KeeperGrokPluginInventory.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'Groundskeeper.psd1') -Force -ErrorAction Stop

    $script:Read = {
        param([string]$Output, [int]$ExitCode, [string[]]$Include = @(), [string[]]$Exclude = @())
        $grokHome = Join-Path $TestDrive ('grok-home-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path (Join-Path $grokHome 'bin') -Force
        $fake = Join-Path (Join-Path $grokHome 'bin') 'grok'
        [System.IO.File]::WriteAllText($fake, "#!/bin/sh`nprintf '%s' '$Output'`nexit $ExitCode`n")
        $null = & chmod +x $fake
        InModuleScope Groundskeeper -Parameters @{ GrokHome = $grokHome; Include = $Include; Exclude = $Exclude } -ScriptBlock {
            param($GrokHome, $Include, $Exclude)
            Get-KeeperGrokPluginInventory -ProviderHome $GrokHome -IncludeMarketplace $Include -ExcludeMarketplace $Exclude
        }
    }
}

Describe 'Get-KeeperGrokPluginInventory' -Skip:($IsWindows -eq $true) {
    It 'reports an empty installed list as a successful inventory with no plugins' {
        $result = & $script:Read '[]' 0
        $result.Success | Should -BeTrue
        $result.Provider | Should -Be 'Grok'
        @($result.Plugins).Count | Should -Be 0
    }

    It 'maps installed plugins and never proposes an update' {
        $json = '[{"name":"tools","version":"1.0.0","marketplace":"divergentcortex","status":"installed"}]'
        $result = & $script:Read $json 0 @('divergentcortex')
        $result.Success | Should -BeTrue
        @($result.Plugins).Count | Should -Be 1
        $row = $result.Plugins[0]
        $row.Provider | Should -Be 'Grok'
        $row.Plugin | Should -Be 'tools'
        $row.Marketplace | Should -Be 'divergentcortex'
        $row.InstalledVersion | Should -Be '1.0.0'
        $row.LatestVersion | Should -BeNullOrEmpty
        $row.LatestVersionVerified | Should -BeFalse
        $row.UpdateAvailable | Should -BeFalse
        $row.Managed | Should -BeFalse
    }

    It 'leaves out plugins from marketplaces the policy excludes' {
        $json = '[{"name":"tools","version":"1.0.0","marketplace":"xAI Official"}]'
        $result = & $script:Read $json 0 @('divergentcortex')
        $result.Success | Should -BeTrue
        @($result.Plugins).Count | Should -Be 0
    }

    It 'fails with the native exit code when the listing fails' {
        $result = & $script:Read '' 3
        $result.Success | Should -BeFalse
        $result.ExitCode | Should -Be 3
        @($result.Plugins).Count | Should -Be 0
    }

    It 'fails when the listing is not JSON' {
        $result = & $script:Read 'not json' 0
        $result.Success | Should -BeFalse
        $result.Reason | Should -Be 'InstalledInventoryUnavailable'
    }

    It 'fails when the listing is an object instead of a list' {
        $result = & $script:Read '{"plugins":[{"name":"tools","marketplace":"divergentcortex"}]}' 0
        $result.Success | Should -BeFalse
        $result.Reason | Should -Be 'InstalledInventoryUnavailable'
        @($result.Plugins).Count | Should -Be 0
    }

    It 'fails when a listed entry has no plugin name' {
        $result = & $script:Read '[{"id":"tools","marketplace":"divergentcortex"}]' 0
        $result.Success | Should -BeFalse
        $result.Reason | Should -Be 'InstalledInventoryUnavailable'
    }

    It 'treats a machine with no grok program as an empty inventory' {
        $emptyHome = Join-Path $TestDrive 'no-grok-home'
        $null = New-Item -ItemType Directory -Path $emptyHome -Force
        $result = InModuleScope Groundskeeper -Parameters @{ EmptyHome = $emptyHome } -ScriptBlock {
            param($EmptyHome)
            Mock Get-Command {} -ParameterFilter { $Name -eq 'grok' }
            Get-KeeperGrokPluginInventory -ProviderHome $EmptyHome
        }
        $result.Success | Should -BeTrue
        $result.ExitCode | Should -Be 0
        @($result.Plugins).Count | Should -Be 0
    }
}

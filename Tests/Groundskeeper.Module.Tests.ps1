#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for how the Groundskeeper module loads and what it exports.

.DESCRIPTION
    Proves that Write-Log comes from the bundled Witness manifest and is not exported, that the module
    exports exactly the three commands and the SyncHash variable, that the plugin switches are gone from
    Get-Groundskeeper and Invoke-Groundskeeper, and that the five pool functions are registered.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Groundskeeper.Module.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    $script:Module = Import-Module (Join-Path $script:ModuleRoot 'Groundskeeper.psd1') -Force -PassThru -ErrorAction Stop
}

Describe 'Groundskeeper module initialization' {
    It 'loads Write-Log from the bundled Witness manifest without exporting it' {
        $witnessRoot = Join-Path $script:ModuleRoot 'Modules/DivergentCortex.Witness'
        $expected = Import-PowerShellDataFile -LiteralPath (Join-Path $witnessRoot 'DivergentCortex.Witness.psd1')
        $logger = InModuleScope Groundskeeper { Get-Command Write-Log }
        $logger.ModuleName | Should -Be 'DivergentCortex.Witness'
        $logger.Module.Version | Should -Be ([version]$expected.ModuleVersion)
        (Get-FileHash -LiteralPath $logger.ScriptBlock.File).Hash |
            Should -Be (Get-FileHash -LiteralPath (Join-Path $witnessRoot 'Public/Write-Log.ps1')).Hash
        @($script:Module.ExportedFunctions.Keys | Sort-Object) | Should -Be @('Get-Groundskeeper', 'Invoke-Groundskeeper', 'Show-Groundskeeper')
    }

    It 'exports the SyncHash variable' {
        @($script:Module.ExportedVariables.Keys) | Should -Contain 'SyncHash'
    }
}

Describe 'Storage-only command surface' {
    It 'offers no plugin, cache, provider or config switches' {
        foreach ($name in 'Plugins', 'Cache', 'Storage', 'Clutter', 'Provider', 'ConfigPath') {
            (Get-Command Get-Groundskeeper).Parameters.ContainsKey($name) | Should -BeFalse -Because "Get-Groundskeeper has no -$name"
            (Get-Command Invoke-Groundskeeper).Parameters.ContainsKey($name) | Should -BeFalse -Because "Invoke-Groundskeeper has no -$name"
        }
    }

    It 'keeps the storage switches' {
        foreach ($name in 'Tree', 'Html', 'OutFile', 'Path', 'MaxDepth', 'Top', 'Show', 'Ascii', 'NoColor', 'CatalogPath') {
            (Get-Command Get-Groundskeeper).Parameters.ContainsKey($name) | Should -BeTrue
        }
        foreach ($name in 'Apply', 'Force', 'CatalogPath', 'ItemId') {
            (Get-Command Invoke-Groundskeeper).Parameters.ContainsKey($name) | Should -BeTrue
        }
    }
}

Describe 'Pool function registration' {
    It 'registers the process readers and the directory worker on the shared pool' {
        $record = InModuleScope Groundskeeper {
            foreach ($name in 'Get-WindowsErrorCode', 'Get-KeeperProcessStartTime', 'Get-KeeperProcessReference', 'Read-KeeperDirectoryWorker') {
                [pscustomobject]@{ Name = $name; Registered = [bool](Register-RunspaceFunction -Name $name -ScriptBlock (Get-Command $name -CommandType Function).ScriptBlock) }
            }
        }
        @($record | Where-Object { -not $_.Registered }).Count | Should -Be 0
    }
}

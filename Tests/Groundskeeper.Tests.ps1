BeforeAll {
    $modulePath = Join-Path (Split-Path -Parent $PSScriptRoot) 'Groundskeeper.psd1'
    $module = Import-Module $modulePath -Force -PassThru -ErrorAction Stop
    $configPath = Join-Path $TestDrive 'storage.psd1'
    @'
@{
    Rules = @(
        @{ Name = 'StorageA'; Type = 'DiskThreshold'; Path = '.'; MinFree = '1' }
        @{ Name = 'StorageB'; Type = 'DiskThreshold'; Path = '.'; MinFree = '1' }
    )
}
'@ | Set-Content -LiteralPath $configPath
}

Describe 'Groundskeeper module initialization' {
    It 'loads Write-Log from the linked Witness manifest without exporting it' {
        $root = Split-Path -Parent $PSScriptRoot
        $witnessRoot = Join-Path $root '_modules/ps/DivergentCortex.Witness'
        $expected = Import-PowerShellDataFile -LiteralPath (Join-Path $witnessRoot 'DivergentCortex.Witness.psd1')
        $logger = InModuleScope Groundskeeper { Get-Command Write-Log }
        $logger.ModuleName | Should -Be 'DivergentCortex.Witness'
        $logger.Module.Version | Should -Be ([version]$expected.ModuleVersion)
        (Get-FileHash -LiteralPath $logger.ScriptBlock.File).Hash |
            Should -Be (Get-FileHash -LiteralPath (Join-Path $witnessRoot 'Public/Write-Log.ps1')).Hash
        @($module.ExportedFunctions.Keys | Sort-Object) | Should -Be @('Get-Groundskeeper', 'Invoke-Groundskeeper')
    }
}

Describe 'Get-Groundskeeper storage assessment' {
    It 'preserves disk rule identity in the public pipeline' {
        $rows = @(Get-Groundskeeper -Storage -ConfigPath $configPath)
        $rows.Count | Should -Be 2
        ($rows | Where-Object Rule -eq 'StorageB' | Measure-Object).Count | Should -Be 1
        $rows[0].Path | Should -Not -BeNullOrEmpty
        $rows[0].Value | Should -BeOfType ([long])
    }

    It 'validates the provider name' {
        { Get-Groundskeeper -Provider Bogus } | Should -Throw
    }
}

Describe 'Invoke-Groundskeeper provider scope' {
    BeforeEach {
        Mock Invoke-KeeperPluginMaintenance -ModuleName Groundskeeper {
            [pscustomobject]@{ Success = $true; ExitCode = 0; UpdatedCount = 0; ProposedCount = 0; RefreshedCount = 0 }
        }
        Mock Invoke-KeeperCacheRetention -ModuleName Groundskeeper {
            [pscustomobject]@{ Success = $true; ExitCode = 0; FolderCount = 0; CandidateCount = 0; RemovedCount = 0; FreedBytes = [long]0 }
        }
    }

    It 'does not invoke cache maintenance for a provider-scoped plugin run' {
        $result = Invoke-Groundskeeper -Provider Claude -Apply -Confirm:$false
        $result.Success | Should -BeTrue
        Should -Invoke Invoke-KeeperPluginMaintenance -ModuleName Groundskeeper -Times 1 -Exactly
        Should -Invoke Invoke-KeeperCacheRetention -ModuleName Groundskeeper -Times 0 -Exactly
    }

    It 'rejects an explicit cache and provider combination before maintenance' {
        $result = Invoke-Groundskeeper -Cache -Provider Claude -Apply -Confirm:$false
        $result.Success | Should -BeFalse
        $result.ExitCode | Should -Be 87
        Should -Invoke Invoke-KeeperPluginMaintenance -ModuleName Groundskeeper -Times 0 -Exactly
        Should -Invoke Invoke-KeeperCacheRetention -ModuleName Groundskeeper -Times 0 -Exactly
    }
}

Describe 'Groundskeeper plugin apply protection' {
    BeforeEach {
        $providerConfig = Join-Path $TestDrive 'provider.psd1'
        @'
@{
    Providers = @{
        Claude = @{ Enabled = $true; Home = '.'; CacheRoot = '.'; SeatProcessNames = @('claude') }
    }
    Rules = @()
}
'@ | Set-Content -LiteralPath $providerConfig
        Mock Enter-KeeperMaintenanceLock -ModuleName Groundskeeper { [pscustomobject]@{ Success = $true; Stream = [System.IO.MemoryStream]::new() } }
        Mock Exit-KeeperMaintenanceLock -ModuleName Groundskeeper {}
        Mock Get-KeeperProviderPluginStatus -ModuleName Groundskeeper { [pscustomobject]@{ Success = $true; Plugins = @(); Marketplaces = @() } }
        Mock Invoke-KeeperProviderPluginUpdate -ModuleName Groundskeeper {}
    }

    It 'does not update when the process scan is unavailable' {
        Mock Get-KeeperActiveProcessPath -ModuleName Groundskeeper {
            [pscustomobject]@{ Success = $false; Reason = 'ProcessListUnreadable'; ExitCode = 13; Seats = @(); Paths = @() }
        }
        $result = Invoke-Groundskeeper -Provider Claude -ConfigPath $providerConfig -Apply -Confirm:$false
        $result.ExitCode | Should -Be 13
        Should -Invoke Get-KeeperProviderPluginStatus -ModuleName Groundskeeper -Times 0 -Exactly
        Should -Invoke Invoke-KeeperProviderPluginUpdate -ModuleName Groundskeeper -Times 0 -Exactly
    }

    It 'cannot select a provider not enabled in configuration' {
        $assessment = @(Get-Groundskeeper -Plugins -Provider Claude -ConfigPath $configPath)
        $assessment.Count | Should -Be 1
        $assessment[0].Reason | Should -Be 'ProviderNotEnabled'
        $result = Invoke-Groundskeeper -Provider Claude -ConfigPath $configPath -Apply -Confirm:$false
        $result.ExitCode | Should -Be 87
        Should -Invoke Enter-KeeperMaintenanceLock -ModuleName Groundskeeper -Times 0 -Exactly
        Should -Invoke Get-KeeperProviderPluginStatus -ModuleName Groundskeeper -Times 0 -Exactly
    }

    It 'skips plugin mutations when the provider has an active seat' {
        Mock Get-KeeperActiveProcessPath -ModuleName Groundskeeper {
            [pscustomobject]@{ Success = $true; Seats = @([pscustomobject]@{ ProcessId = 42 }); Paths = @() }
        }
        $result = Invoke-Groundskeeper -Provider Claude -ConfigPath $providerConfig -Apply -Confirm:$false
        $result.Success | Should -BeFalse
        $result.ExitCode | Should -Be 170
        Should -Invoke Get-KeeperActiveProcessPath -ModuleName Groundskeeper -Times 1 -Exactly
        Should -Invoke Get-KeeperProviderPluginStatus -ModuleName Groundskeeper -Times 0 -Exactly
        Should -Invoke Invoke-KeeperProviderPluginUpdate -ModuleName Groundskeeper -Times 0 -Exactly
    }
}

Describe 'Registered marketplace version authority' {
    It 'uses the correct source manifest for Claude and Codex' {
        $marketRoot = Join-Path $TestDrive 'market'
        $catalogFolder = Join-Path $marketRoot '.claude-plugin'
        $sourceFolder = Join-Path $marketRoot 'plugins/tools'
        $claudeFolder = Join-Path $sourceFolder '.claude-plugin'
        $null = New-Item -ItemType Directory -Force -Path $catalogFolder, $claudeFolder
        '{"name":"example","plugins":[{"name":"tools","source":"./plugins/tools","version":"1.0.0"}]}' |
            Set-Content -LiteralPath (Join-Path $catalogFolder 'marketplace.json')
        '{"name":"tools","version":"2.0.0"}' | Set-Content -LiteralPath (Join-Path $claudeFolder 'plugin.json')
        '{"name":"tools","version":"3.0.0"}' | Set-Content -LiteralPath (Join-Path $sourceFolder 'plugin.json')
        InModuleScope Groundskeeper -Parameters @{ Root = $marketRoot } {
            param($Root)
            $market = [pscustomobject]@{ Name = 'example'; Root = $Root }
            $catalogs = @{}
            (Get-KeeperRegisteredPluginVersion -Marketplace $market -Plugin tools -Provider Claude -Catalogs $catalogs).Version | Should -Be '2.0.0'
            (Get-KeeperRegisteredPluginVersion -Marketplace $market -Plugin tools -Provider Codex -Catalogs $catalogs).Version | Should -Be '3.0.0'
            (Get-KeeperRegisteredPluginVersion -Marketplace $market -Plugin missing -Provider Codex -Catalogs $catalogs).Listed | Should -BeFalse
            $catalogs.Count | Should -Be 1
        }
    }
}

Describe 'Verified plugin update outcomes' {
    It 'does not count a matching version in a different scope' -Skip:(-not (Get-Command true -CommandType Application -ErrorAction SilentlyContinue)) {
        Mock Get-Command -ModuleName Groundskeeper -ParameterFilter { $Name -eq 'claude' } {
            Get-Command true -CommandType Application | Select-Object -First 1
        }
        Mock Get-KeeperProviderPluginStatus -ModuleName Groundskeeper {
            [pscustomobject]@{
                Success = $true
                Plugins = @([pscustomobject]@{
                    Id = 'tools@example'; Marketplace = 'example'; Scope = 'project'; InstalledVersion = '2.0.0'
                })
            }
        }

        $providerHome = Join-Path $TestDrive 'selected-home'
        InModuleScope Groundskeeper -Parameters @{ HomePath = $providerHome } {
            param($HomePath)
            $plugin = [pscustomobject]@{
                Provider = 'Claude'; Id = 'tools@example'; Marketplace = 'example'; Scope = 'user'
                InstalledVersion = '1.0.0'; LatestVersion = '2.0.0'
            }
            $result = Invoke-KeeperProviderPluginUpdate -Plugin $plugin -ProviderHome $HomePath -Confirm:$false
            $result.Success | Should -BeFalse
            $result.Updated | Should -BeFalse
            $result.Reason | Should -Be 'VerificationFailed'
        }
        Should -Invoke Get-KeeperProviderPluginStatus -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
            $ProviderHome -like '*selected-home'
        }
    }
}

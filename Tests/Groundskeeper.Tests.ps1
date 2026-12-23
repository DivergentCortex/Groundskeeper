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
        $witnessRoot = Join-Path $root 'Modules/DivergentCortex.Witness'
        $expected = Import-PowerShellDataFile -LiteralPath (Join-Path $witnessRoot 'DivergentCortex.Witness.psd1')
        $logger = InModuleScope Groundskeeper { Get-Command Write-Log }
        $logger.ModuleName | Should -Be 'DivergentCortex.Witness'
        $logger.Module.Version | Should -Be ([version]$expected.ModuleVersion)
        (Get-FileHash -LiteralPath $logger.ScriptBlock.File).Hash |
            Should -Be (Get-FileHash -LiteralPath (Join-Path $witnessRoot 'Public/Write-Log.ps1')).Hash
        @($module.ExportedFunctions.Keys | Sort-Object) | Should -Be @('Get-Groundskeeper', 'Invoke-Groundskeeper', 'Show-Groundskeeper')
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
        $result = Invoke-Groundskeeper -Plugins -Provider Claude -Apply -Confirm:$false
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
        Claude = @{ Enabled = $true; Home = '__HOME__'; CacheRoot = '__HOME__'; SeatProcessNames = @('claude') }
    }
    Rules = @()
}
'@.Replace('__HOME__', $TestDrive) | Set-Content -LiteralPath $providerConfig
        Mock Enter-KeeperMaintenanceLock -ModuleName Groundskeeper { [pscustomobject]@{ Success = $true; Stream = [System.IO.MemoryStream]::new() } }
        Mock Exit-KeeperMaintenanceLock -ModuleName Groundskeeper {}
        Mock Get-KeeperProviderPluginStatus -ModuleName Groundskeeper { [pscustomobject]@{ Success = $true; Plugins = @(); Marketplaces = @() } }
        Mock Invoke-KeeperProviderPluginUpdate -ModuleName Groundskeeper {}
    }

    It 'does not update when the process scan is unavailable' {
        Mock Get-KeeperActiveProcessPath -ModuleName Groundskeeper {
            [pscustomobject]@{ Success = $false; Reason = 'ProcessListUnreadable'; ExitCode = 13; Seats = @(); Paths = @() }
        }
        $result = Invoke-Groundskeeper -Plugins -Provider Claude -ConfigPath $providerConfig -Apply -Confirm:$false
        $result.ExitCode | Should -Be 13
        Should -Invoke Get-KeeperProviderPluginStatus -ModuleName Groundskeeper -Times 0 -Exactly
        Should -Invoke Invoke-KeeperProviderPluginUpdate -ModuleName Groundskeeper -Times 0 -Exactly
    }

    It 'cannot select a provider not enabled in configuration' {
        $assessment = @(Get-Groundskeeper -Plugins -Provider Claude -ConfigPath $configPath)
        $assessment.Count | Should -Be 1
        $assessment[0].Reason | Should -Be 'the provider is not enabled in the configuration'
        $result = Invoke-Groundskeeper -Plugins -Provider Claude -ConfigPath $configPath -Apply -Confirm:$false
        $result.ExitCode | Should -Be 87
        Should -Invoke Enter-KeeperMaintenanceLock -ModuleName Groundskeeper -Times 0 -Exactly
        Should -Invoke Get-KeeperProviderPluginStatus -ModuleName Groundskeeper -Times 0 -Exactly
    }

    It 'skips plugin mutations when the provider has an active seat' {
        Mock Get-KeeperActiveProcessPath -ModuleName Groundskeeper {
            [pscustomobject]@{ Success = $true; Seats = @([pscustomobject]@{ ProcessId = 42 }); Paths = @() }
        }
        $result = Invoke-Groundskeeper -Plugins -Provider Claude -ConfigPath $providerConfig -Apply -Confirm:$false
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

Describe 'Groundskeeper health sections' {
    BeforeAll {
        $cacheRoot = Join-Path $TestDrive 'section-cache'
        foreach ($version in '1.0.0', '2.0.0') {
            $folder = Join-Path $cacheRoot "example/tools/$version"
            $null = New-Item -ItemType Directory -Path $folder -Force
            $file = Join-Path $folder 'plugin.json'
            [System.IO.File]::WriteAllText($file, '{"name":"tools"}')
            (Get-Item -LiteralPath $file).LastWriteTime = (Get-Date).AddDays(-3)
        }
        $sectionConfig = Join-Path $TestDrive 'sections.psd1'
        [System.IO.File]::WriteAllText($sectionConfig, @"
@{
    Providers = @{}
    Rules = @(
        @{ Name = 'ExampleCache'; Type = 'VersionedCache'; Root = '$cacheRoot'; Marketplaces = @('example'); Plugins = @('tools'); KeepNewest = 1; QuietMinutes = 0 }
        @{ Name = 'ExampleStorage'; Type = 'DiskThreshold'; Path = '$TestDrive'; MinFree = '1' }
    )
}
"@)
        $script:SectionRows = @(Get-Groundskeeper -Plugins -Cache -Storage -Clutter -ConfigPath $sectionConfig)
    }

    It 'puts the shared report type first on every row so one table view renders every section' {
        $cache = @($script:SectionRows | Where-Object Section -eq 'Cache health')
        $storage = @($script:SectionRows | Where-Object Section -eq 'Storage health')
        $cache.Count | Should -BeGreaterThan 0
        $storage.Count | Should -BeGreaterThan 0
        $cache[0].PSObject.TypeNames[0] | Should -Be 'Groundskeeper.HealthReportRow'
        $storage[0].PSObject.TypeNames[0] | Should -Be 'Groundskeeper.HealthReportRow'
        $cache[0].PSObject.TypeNames | Should -Contain 'Groundskeeper.CacheHealthRow'
    }

    It 'names the rule on every cache row' {
        $cache = @($script:SectionRows | Where-Object Section -eq 'Cache health')
        @($cache | Where-Object { [string]::IsNullOrEmpty($_.Rule) }).Count | Should -Be 0
        @($cache | Where-Object Rule -eq 'ExampleCache').Count | Should -Be 3
    }

    It 'emits one cache record per cached version with its status, size and reason' {
        $versions = @($script:SectionRows | Where-Object { $_.Section -eq 'Cache health' -and $_.Metric -ne 'Cache summary' })
        $versions.Count | Should -Be 2
        $old = $versions | Where-Object LocalVersion -eq '1.0.0'
        $new = $versions | Where-Object LocalVersion -eq '2.0.0'
        $old.Status | Should -Be 'Removal candidate'
        $new.Status | Should -Be 'Protected'
        $new.Reason | Should -Match 'newest'
        foreach ($row in $versions) {
            $row.Plugin | Should -Be 'tools'
            $row.Marketplace | Should -Be 'example'
            $row.Path | Should -Match 'example/tools/'
            $row.SizeBytes | Should -BeGreaterThan 0
            $row.Reason | Should -Not -BeNullOrEmpty
        }
    }

    It 'keeps the per-rule totals as one summary row that sums the removal candidates' {
        $summary = @($script:SectionRows | Where-Object { $_.Section -eq 'Cache health' -and $_.Metric -eq 'Cache summary' })
        $summary.Count | Should -Be 1
        $summary[0].Value | Should -Be 2
        $summary[0].Reason | Should -Match '1 removal candidates'
        $summary[0].SizeBytes | Should -Be (($script:SectionRows | Where-Object { $_.Status -eq 'Removal candidate' }).SizeBytes)
    }

    It 'keeps the storage value in raw bytes and shows it in GiB' {
        $storage = $script:SectionRows | Where-Object { $_.Section -eq 'Storage health' } | Select-Object -First 1
        $storage.Value | Should -BeOfType ([long])
        $storage.Unit | Should -Be 'bytes'
        $text = ($storage | Format-Table | Out-String -Width 250)
        $text | Should -Match 'GiB'
        $text | Should -Not -Match ([regex]::Escape(('{0:N0}' -f $storage.Value)))
    }

    It 'renders every section as its own titled table from one view' {
        $text = ($script:SectionRows | Format-Table | Out-String -Width 250)
        foreach ($title in 'Cache health', 'Storage health') {
            $text | Should -Match ([regex]::Escape($title))
        }
        $text | Should -Match 'Removal candidate'
        $text | Should -Match 'Protected'
        $text | Should -Match 'min 1 bytes'
        $text | Should -Match 'free [\d.]+ GiB'
        $text | Should -Not -Match 'Installed / Metric'
        $text | Should -Not -Match 'Available / Value'
    }

    It 'emits the rows of one section together so each section prints one table' {
        $order = @($script:SectionRows.Section)
        $runs = 0
        for ($i = 0; $i -lt $order.Count; $i++) { if ($i -eq 0 -or $order[$i] -ne $order[$i - 1]) { $runs++ } }
        $runs | Should -Be @($order | Select-Object -Unique).Count
    }

    It 'leaves the records the same with and without a view' {
        $describe = { param($rows) @($rows | ForEach-Object { ($_.PSObject.TypeNames -join '>') + '|' + ($_.PSObject.Properties.Name -join ',') }) }
        $countBefore = @($script:SectionRows).Count
        $before = & $describe $script:SectionRows
        $null = $script:SectionRows | Format-Table | Out-String
        $after = & $describe $script:SectionRows
        @($script:SectionRows).Count | Should -Be $countBefore
        $after | Should -Be $before
        @($before | ForEach-Object { ($_ -split '\|')[1] } | Sort-Object -Unique).Count | Should -Be 1
    }

    It 'gives a cache row a provider even when the rule name names none' {
        $cache = @($script:SectionRows | Where-Object Section -eq 'Cache health')
        @($cache | Where-Object { $_.Provider -ne 'Custom' }).Count | Should -Be 0
    }

    It 'reports a rule file that cannot be read on every rule-driven section' {
        $missing = Join-Path $TestDrive 'no-such-rules.psd1'
        $rows = @(Get-Groundskeeper -Plugins -Cache -Storage -Clutter -ConfigPath $missing)
        $failed = @($rows | Where-Object { $_.Status -eq 'Assessment failed' -and $_.Section -in 'Cache health', 'Clutter health', 'Storage health' })
        @($failed.Section | Sort-Object -Unique) | Should -Be @('Cache health', 'Clutter health', 'Storage health')
    }
}

Describe 'Groundskeeper inventory-only providers' {
    BeforeEach {
        $inventoryConfig = Join-Path $TestDrive 'inventory.psd1'
        [System.IO.File]::WriteAllText($inventoryConfig, "@{ Providers = @{ Gemini = @{ Enabled = `$true; Home = '~/.gemini-fixture'; PluginRoot = '~/.gemini-fixture/plugins'; InventoryOnly = `$true } }; Rules = @() }")
        Mock Enter-KeeperMaintenanceLock -ModuleName Groundskeeper { [pscustomobject]@{ Success = $true; Stream = [System.IO.MemoryStream]::new() } }
        Mock Exit-KeeperMaintenanceLock -ModuleName Groundskeeper {}
        Mock Get-KeeperActiveProcessPath -ModuleName Groundskeeper { [pscustomobject]@{ Success = $true; Seats = @(); Paths = @() } }
        Mock Get-KeeperProviderPluginStatus -ModuleName Groundskeeper { [pscustomobject]@{ Success = $true; Plugins = @(); Marketplaces = @() } }
        Mock Invoke-KeeperProviderPluginUpdate -ModuleName Groundskeeper {}
    }

    It 'applies without protection settings and never reads or updates the provider' {
        $result = Invoke-Groundskeeper -Plugins -Provider Gemini -ConfigPath $inventoryConfig -Apply -Confirm:$false
        $result.Success | Should -BeTrue
        $result.ExitCode | Should -Be 0
        Should -Invoke Get-KeeperProviderPluginStatus -ModuleName Groundskeeper -Times 0 -Exactly
        Should -Invoke Invoke-KeeperProviderPluginUpdate -ModuleName Groundskeeper -Times 0 -Exactly
    }

    It 'accepts Gemini and Grok as provider names' {
        { Get-Groundskeeper -Plugins -Provider Gemini, Grok -ConfigPath $inventoryConfig } | Should -Not -Throw
    }
}

Describe 'Groundskeeper public command logging' {
    BeforeEach {
        Mock Write-Log -ModuleName Groundskeeper {}
    }

    It 'logs the start and the completion of Get-Groundskeeper' {
        $null = @(Get-Groundskeeper -Storage -ConfigPath $configPath)
        Should -Invoke Write-Log -ModuleName Groundskeeper -ParameterFilter { $Message -like 'Starting Get-Groundskeeper*' -and $Severity -eq 'Info' }
        Should -Invoke Write-Log -ModuleName Groundskeeper -ParameterFilter { $Message -like 'Get-Groundskeeper completed*' -and $Severity -eq 'Success' }
    }

    It 'logs the start and the completion of Invoke-Groundskeeper' {
        Mock Invoke-KeeperPluginMaintenance -ModuleName Groundskeeper {
            [pscustomobject]@{ Success = $true; ExitCode = 0; UpdatedCount = 0; ProposedCount = 0; RefreshedCount = 0 }
        }
        Mock Invoke-KeeperCacheRetention -ModuleName Groundskeeper {
            [pscustomobject]@{ Success = $true; ExitCode = 0; FolderCount = 0; CandidateCount = 0; RemovedCount = 0; FreedBytes = [long]0 }
        }
        $null = Invoke-Groundskeeper -Plugins -Cache
        Should -Invoke Write-Log -ModuleName Groundskeeper -ParameterFilter { $Message -like 'Starting Invoke-Groundskeeper*' -and $Severity -eq 'Info' }
        Should -Invoke Write-Log -ModuleName Groundskeeper -ParameterFilter { $Message -like 'Invoke-Groundskeeper completed*' -and $Severity -eq 'Success' }
    }
}

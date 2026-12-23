#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the progress bars and per-provider timing lines of the Get-Groundskeeper scans.

.DESCRIPTION
    Write-Progress and Write-Log are mocked inside the module, so each test reads exactly what
    the scan reported: bar activity, status, percent, time remaining, completion and the
    per-provider log lines. Provider inventories are mocked, so nothing real is queried.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Get-Groundskeeper.Progress.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'Groundskeeper.psd1') -Force -ErrorAction Stop
}

Describe 'Get-KeeperPluginStatus progress and timing' {
    BeforeEach {
        Mock Write-Progress -ModuleName Groundskeeper {}
        Mock Write-Log -ModuleName Groundskeeper {}
        $script:StatusConfig = Join-Path $TestDrive 'providers.psd1'
        [System.IO.File]::WriteAllText($script:StatusConfig, "@{ Providers = @{ Gemini = @{ Enabled = `$true; Home = '~/.gemini-fixture'; PluginRoot = '~/.gemini-fixture/plugins'; InventoryOnly = `$true }; Grok = @{ Enabled = `$true; Home = '~/.grok-fixture'; PluginRoot = '~/.grok-fixture/plugins'; InventoryOnly = `$true } }; Rules = @() }")
        $script:RunStatus = {
            InModuleScope Groundskeeper -Parameters @{ Config = $script:StatusConfig } -ScriptBlock {
                param($Config)
                $null = @(Get-KeeperPluginStatus -Provider Gemini, Grok -ConfigPath $Config)
            }
        }
    }

    It 'shows one bar position per provider with a time estimate from the second provider on' {
        Mock Get-KeeperProviderPluginStatus -ModuleName Groundskeeper { [pscustomobject]@{ Success = $true; Plugins = @(); Marketplaces = @(); UnloadedCopies = @() } }
        & $script:RunStatus
        Should -Invoke Write-Progress -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
            $Activity -eq 'Get-KeeperPluginStatus checking providers' -and $Status -eq 'Gemini (1 of 2)' -and $PercentComplete -eq 0 -and $SecondsRemaining -eq -1
        }
        Should -Invoke Write-Progress -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
            $Activity -eq 'Get-KeeperPluginStatus checking providers' -and $Status -eq 'Grok (2 of 2)' -and $PercentComplete -eq 50 -and $SecondsRemaining -ge 0
        }
        Should -Invoke Write-Progress -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
            $Activity -eq 'Get-KeeperPluginStatus checking providers' -and $Completed
        }
    }

    It 'logs one Info line per provider with its elapsed time' {
        Mock Get-KeeperProviderPluginStatus -ModuleName Groundskeeper { [pscustomobject]@{ Success = $true; Plugins = @(); Marketplaces = @(); UnloadedCopies = @() } }
        & $script:RunStatus
        foreach ($name in 'Gemini', 'Grok') {
            Should -Invoke Write-Log -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
                $Severity -eq 'Info' -and $Message -match "^Plugin status for provider '$name' finished in \d+ ms: 0 installation\(s\), 0 unloaded copy\(ies\)$"
            }
        }
    }

    It 'logs an Info line with the elapsed time for a provider that shares an installation store' {
        $shared = Join-Path $TestDrive 'shared-store'
        $null = New-Item -ItemType Directory -Path $shared -Force
        foreach ($seatName in 'seat-a', 'seat-b') {
            $seatHome = Join-Path $TestDrive $seatName
            $null = New-Item -ItemType Directory -Path $seatHome -Force
            $null = New-Item -ItemType SymbolicLink -Path (Join-Path $seatHome 'plugins') -Target $shared
        }
        $sharedConfig = Join-Path $TestDrive 'shared-providers.psd1'
        $seatA = Join-Path $TestDrive 'seat-a'
        $seatB = Join-Path $TestDrive 'seat-b'
        [System.IO.File]::WriteAllText($sharedConfig, "@{ Providers = @{ Gemini = @{ Enabled = `$true; Home = '$seatA'; PluginRoot = '$seatA/plugins'; InventoryOnly = `$true }; Grok = @{ Enabled = `$true; Home = '$seatB'; PluginRoot = '$seatB/plugins'; InventoryOnly = `$true } }; Rules = @() }")
        Mock Get-KeeperProviderPluginStatus -ModuleName Groundskeeper { [pscustomobject]@{ Success = $true; Plugins = @(); Marketplaces = @(); UnloadedCopies = @() } }
        InModuleScope Groundskeeper -Parameters @{ Config = $sharedConfig } -ScriptBlock {
            param($Config)
            $null = @(Get-KeeperPluginStatus -Provider Gemini, Grok -ConfigPath $Config)
        }
        Should -Invoke Get-KeeperProviderPluginStatus -ModuleName Groundskeeper -Times 1 -Exactly
        Should -Invoke Write-Log -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
            $Severity -eq 'Info' -and $Message -match "^Plugin status for provider 'Grok' finished in \d+ ms: it shares the installation store assessed as 'Gemini'$"
        }
    }

    It 'logs a Warning with the reason and elapsed time when a provider inventory fails' {
        Mock Get-KeeperProviderPluginStatus -ModuleName Groundskeeper { [pscustomobject]@{ Success = $false; Reason = 'ProviderListUnreadable'; Plugins = @(); Marketplaces = @(); UnloadedCopies = @() } }
        & $script:RunStatus
        foreach ($name in 'Gemini', 'Grok') {
            Should -Invoke Write-Log -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
                $Severity -eq 'Warning' -and $Message -match "^Plugin status for provider '$name' failed after \d+ ms: ProviderListUnreadable$"
            }
        }
    }

    It 'gives each row the result of its own provider, not the result of the whole run' {
        Mock Get-KeeperProviderPluginStatus -ModuleName Groundskeeper {
            if ($Provider -eq 'Gemini') {
                [pscustomobject]@{ Success = $true; Plugins = @([pscustomobject]@{ Provider = 'Gemini'; Marketplace = 'mk'; Plugin = 'good'; Id = 'good'; Lifecycle = 'Custom marketplace'; Managed = $true }); Marketplaces = @(); UnloadedCopies = @() }
            }
            else {
                [pscustomobject]@{ Success = $false; Reason = 'ProviderListUnreadable'; Plugins = @(); Marketplaces = @(); UnloadedCopies = @() }
            }
        }
        $rows = InModuleScope Groundskeeper -Parameters @{ Config = $script:StatusConfig } -ScriptBlock {
            param($Config)
            @(Get-KeeperPluginStatus -Provider Gemini, Grok -ConfigPath $Config)
        }
        $good = $rows | Where-Object { $_.Plugin -eq 'good' }
        $failed = $rows | Where-Object { $_.Provider -eq 'Grok' }
        $good.Success | Should -BeTrue
        $good.ExitCode | Should -Be 0
        $failed.Success | Should -BeFalse
        $failed.ExitCode | Should -Be 13
        @($rows | Where-Object { $_.Success -eq $false }).Count | Should -Be 1
    }
}

Describe 'Invoke-KeeperCacheRetention progress for disk and clutter rules' {
    BeforeEach {
        Mock Write-Progress -ModuleName Groundskeeper {}
        Mock Write-Log -ModuleName Groundskeeper {}
        $stale = Join-Path $TestDrive 'stale'
        $null = New-Item -ItemType Directory -Path $stale -Force
        [System.IO.File]::WriteAllBytes((Join-Path $stale 'a.tmp'), [byte[]]::new(10))
        (Get-Item -LiteralPath (Join-Path $stale 'a.tmp')).LastWriteTime = (Get-Date).AddDays(-40)
        $script:RuleConfig = Join-Path $TestDrive 'disk-and-clutter.psd1'
        [System.IO.File]::WriteAllText($script:RuleConfig, "@{ Rules = @(@{ Name = 'DiskA'; Type = 'DiskThreshold'; Path = '.'; MinFree = '1' }, @{ Name = 'DiskB'; Type = 'DiskThreshold'; Path = '.'; MinFree = '1' }, @{ Name = 'Tmp'; Type = 'Clutter'; Path = '$stale'; Pattern = '*.tmp'; EntryKind = 'File'; MinAgeDays = 7 }) }")
        $summary = InModuleScope Groundskeeper -Parameters @{ Config = $script:RuleConfig } -ScriptBlock {
            param($Config)
            Invoke-KeeperCacheRetention -ConfigPath $Config -ReturnSummary
        }
        $script:Summary = $summary
    }

    It 'completes the scan it reports on' {
        $script:Summary.Success | Should -BeTrue
        @($script:Summary.DiskChecks).Count | Should -Be 2
        @($script:Summary.ClutterChecks).Count | Should -Be 1
    }

    It 'shows the disk check bar from 0 of 2 to 2 of 2 and closes it' {
        foreach ($state in @(@{ Done = 0; Percent = 0; Calls = 1 }, @{ Done = 1; Percent = 50; Calls = 2 }, @{ Done = 2; Percent = 100; Calls = 1 })) {
            Should -Invoke Write-Progress -ModuleName Groundskeeper -Times $state.Calls -Exactly -ParameterFilter {
                $Activity -eq 'Invoke-KeeperCacheRetention checking free space' -and $Status -eq "$($state.Done) of 2 processed" -and $PercentComplete -eq $state.Percent
            }
        }
        Should -Invoke Write-Progress -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
            $Activity -eq 'Invoke-KeeperCacheRetention checking free space' -and $Completed
        }
    }

    It 'shows the clutter bar reaching 1 of 1 and closes it' {
        Should -Invoke Write-Progress -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
            $Activity -eq 'Invoke-KeeperCacheRetention measuring clutter folders' -and $Status -eq '0 of 1 processed' -and $PercentComplete -eq 0
        }
        Should -Invoke Write-Progress -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
            $Activity -eq 'Invoke-KeeperCacheRetention measuring clutter folders' -and $Status -eq '1 of 1 processed' -and $PercentComplete -eq 100
        }
        Should -Invoke Write-Progress -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
            $Activity -eq 'Invoke-KeeperCacheRetention measuring clutter folders' -and $Completed
        }
    }
}

Describe 'Get-KeeperHealthReport stage bar' {
    BeforeEach {
        Mock Write-Progress -ModuleName Groundskeeper {}
        Mock Write-Log -ModuleName Groundskeeper {}
        $script:StageConfig = Join-Path $TestDrive 'stage.psd1'
        [System.IO.File]::WriteAllText($script:StageConfig, "@{ Rules = @(@{ Name = 'Disk'; Type = 'DiskThreshold'; Path = '.'; MinFree = '1' }) }")
        $script:StageRows = InModuleScope Groundskeeper -Parameters @{ Config = $script:StageConfig } -ScriptBlock {
            param($Config)
            @(Get-KeeperHealthReport -ConfigPath $Config)
        }
    }

    It 'still returns the assessment rows' {
        @($script:StageRows | Where-Object Section -eq 'Storage health').Count | Should -Be 1
    }

    It 'walks the three stages on bar 1, reaches 100 percent and closes it' {
        foreach ($state in @(@{ Stage = 1; Percent = 0 }, @{ Stage = 2; Percent = 33 }, @{ Stage = 3; Percent = 67 })) {
            Should -Invoke Write-Progress -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
                $Id -eq 1 -and $Activity -eq 'Get-Groundskeeper assessment' -and $Status -like "Stage $($state.Stage) of 3: *" -and $PercentComplete -eq $state.Percent
            }
        }
        Should -Invoke Write-Progress -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
            $Id -eq 1 -and $Activity -eq 'Get-Groundskeeper assessment' -and $Status -eq 'All 3 stages finished' -and $PercentComplete -eq 100 -and $SecondsRemaining -eq 0
        }
        Should -Invoke Write-Progress -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
            $Id -eq 1 -and $Activity -eq 'Get-Groundskeeper assessment' -and $Completed
        }
    }

    It 'gives the estimate once a stage has finished' {
        Should -Invoke Write-Progress -ModuleName Groundskeeper -Times 3 -Exactly -ParameterFilter {
            $Id -eq 1 -and $Activity -eq 'Get-Groundskeeper assessment' -and $SecondsRemaining -ge 0
        }
    }
}

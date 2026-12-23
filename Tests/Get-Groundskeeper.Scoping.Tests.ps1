#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for per-section scoping, the shared Codex plugin list and the clutter report order.

.DESCRIPTION
    Provider commands, the native runner and the cache scan are mocked inside the module, so
    each test reads which checks a scoped report ran, how often Codex was asked for its plugin
    list, and how the clutter rows were ordered and totalled. Nothing real is queried.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Get-Groundskeeper.Scoping.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'Groundskeeper.psd1') -Force -ErrorAction Stop
}

Describe 'Get-KeeperHealthReport section scoping' {
    BeforeEach {
        Mock Write-Progress -ModuleName Groundskeeper {}
        Mock Write-Log -ModuleName Groundskeeper {}
        Mock Get-KeeperPluginStatus -ModuleName Groundskeeper { @() }
        Mock Invoke-KeeperCacheRetention -ModuleName Groundskeeper {
            [pscustomobject]@{
                Success = $true; CacheRuleNames = @(); Folders = @(); Errors = @(); DiskChecks = @(); ClutterChecks = @()
                RuleProvider = @{}; FolderCount = 0; CandidateCount = 0; CandidateBytes = 0
            }
        }
        $script:Report = {
            param($Sections, $Providers)
            InModuleScope Groundskeeper -Parameters @{ Sections = $Sections; Providers = $Providers } -ScriptBlock {
                param($Sections, $Providers)
                $null = @(Get-KeeperHealthReport -Provider $Providers -IncludeSection $Sections)
            }
        }
    }

    It 'runs only the disk rules and no plugin status for the storage section' {
        & $script:Report @('Storage health') @('All')
        Should -Invoke Get-KeeperPluginStatus -ModuleName Groundskeeper -Times 0 -Exactly
        Should -Invoke Invoke-KeeperCacheRetention -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
            @($RuleType).Count -eq 1 -and $RuleType -contains 'DiskThreshold'
        }
    }

    It 'asks plugin status for Gemini only when the clutter section needs unloaded copies' {
        & $script:Report @('Clutter health') @('All')
        Should -Invoke Get-KeeperPluginStatus -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
            @($Provider).Count -eq 1 -and $Provider -contains 'Gemini'
        }
        Should -Invoke Invoke-KeeperCacheRetention -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
            @($RuleType).Count -eq 1 -and $RuleType -contains 'Clutter'
        }
    }

    It 'skips plugin status for the clutter section when Gemini is not in scope' {
        & $script:Report @('Clutter health') @('Claude')
        Should -Invoke Get-KeeperPluginStatus -ModuleName Groundskeeper -Times 0 -Exactly
    }

    It 'runs no cache scan for the plugin section' {
        & $script:Report @('Plugin health') @('All')
        Should -Invoke Get-KeeperPluginStatus -ModuleName Groundskeeper -Times 1 -Exactly
        Should -Invoke Invoke-KeeperCacheRetention -ModuleName Groundskeeper -Times 0 -Exactly
    }

    It 'runs every check when no section is named' {
        InModuleScope Groundskeeper {
            $null = @(Get-KeeperHealthReport)
        }
        Should -Invoke Get-KeeperPluginStatus -ModuleName Groundskeeper -Times 1 -Exactly
        Should -Invoke Invoke-KeeperCacheRetention -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter { -not $RuleType }
    }
}

Describe 'Get-KeeperCodexPluginList shared answer' {
    BeforeEach {
        Mock Write-Log -ModuleName Groundskeeper {}
        Mock Get-Command -ModuleName Groundskeeper { [pscustomobject]@{ Source = '/fixture/codex' } } -ParameterFilter { $Name -eq 'codex' }
        Mock Invoke-KeeperNativeCommand -ModuleName Groundskeeper {
            [pscustomobject]@{ Success = $false; ExitCode = 258; StandardOutput = ''; StandardError = 'slow'; TimedOut = $true; ElapsedMilliseconds = 60000; Reason = 'NativeCommandTimedOut' }
        }
    }

    It 'starts Codex once for two callers that share a run cache and returns the stored failure to both' {
        $second = InModuleScope Groundskeeper {
            $run = @{}
            $first = Get-KeeperCodexPluginList -ProviderHome '/fixture/home' -Cache $run
            $again = Get-KeeperCodexPluginList -ProviderHome '/fixture/home' -Cache $run
            [pscustomobject]@{ First = $first; Again = $again }
        }
        Should -Invoke Invoke-KeeperNativeCommand -ModuleName Groundskeeper -Times 1 -Exactly
        $second.First.Reused | Should -BeFalse
        $second.Again.Reused | Should -BeTrue
        $second.Again.TimedOut | Should -BeTrue
        $second.Again.Reason | Should -Be 'NativeCommandTimedOut'
    }

    It 'starts Codex again for another Codex home' {
        InModuleScope Groundskeeper {
            $run = @{}
            $null = Get-KeeperCodexPluginList -ProviderHome '/fixture/one' -Cache $run
            $null = Get-KeeperCodexPluginList -ProviderHome '/fixture/two' -Cache $run
        }
        Should -Invoke Invoke-KeeperNativeCommand -ModuleName Groundskeeper -Times 2 -Exactly
    }

    It 'starts Codex on every call when no run cache is given' {
        InModuleScope Groundskeeper {
            $null = Get-KeeperCodexPluginList -ProviderHome '/fixture/home'
            $null = Get-KeeperCodexPluginList -ProviderHome '/fixture/home'
        }
        Should -Invoke Invoke-KeeperNativeCommand -ModuleName Groundskeeper -Times 2 -Exactly
    }

    It 'reports a missing codex program without starting anything' {
        Mock Get-Command -ModuleName Groundskeeper { $null } -ParameterFilter { $Name -eq 'codex' }
        $result = InModuleScope Groundskeeper {
            Get-KeeperCodexPluginList -ProviderHome '/fixture/home' -Cache @{}
        }
        $result.Success | Should -BeFalse
        $result.Reason | Should -Be 'ProviderExecutableMissing'
        Should -Invoke Invoke-KeeperNativeCommand -ModuleName Groundskeeper -Times 0 -Exactly
    }
}

Describe 'Format-KeeperClutterSection order and total' {
    BeforeEach {
        Mock Write-Log -ModuleName Groundskeeper {}
        $script:Format = {
            param($Specs)
            InModuleScope Groundskeeper -Parameters @{ Specs = $Specs } -ScriptBlock {
                param($Specs)
                $rows = foreach ($spec in $Specs) {
                    New-KeeperHealthRow -Section 'Clutter health' -Status $spec.Status -Metric 'Stale entries' -Rule $spec.Rule -SizeBytes $spec.Size
                }
                @(Format-KeeperClutterSection -Row @($rows))
            }
        }
    }

    It 'lists failed rows first, measured rows largest first and a closing total of the measured bytes' {
        $out = & $script:Format @(
            @{ Rule = 'Small'; Status = 'Report only'; Size = 100 },
            @{ Rule = 'Broken'; Status = 'Assessment failed'; Size = $null },
            @{ Rule = 'Large'; Status = 'Report only'; Size = 5000 },
            @{ Rule = 'Middle'; Status = 'Report only'; Size = 900 })
        @($out | ForEach-Object { if ($_.Metric -eq 'Clutter total') { 'TOTAL' } else { $_.Rule } }) | Should -Be @('Broken', 'Large', 'Middle', 'Small', 'TOTAL')
        $total = $out[-1]
        $total.SizeBytes | Should -Be 6000
        $total.Value | Should -Be 3
        $total.Unit | Should -Be 'folders'
        $total.Reason | Should -Match 'nothing is removed automatically'
    }

    It 'says nothing stale was found and totals zero when no row was measured' {
        $out = & $script:Format @()
        $out.Count | Should -Be 1
        $out[0].SizeBytes | Should -Be 0
        $out[0].Reason | Should -Match 'nothing stale was found'
    }

    It 'names rows that could not be sized and leaves them out of the total' {
        $out = & $script:Format @(
            @{ Rule = 'Sized'; Status = 'Report only'; Size = 400 },
            @{ Rule = 'Unsized'; Status = 'Report only'; Size = $null })
        $out[-1].SizeBytes | Should -Be 400
        $out[-1].Reason | Should -Match '1 row\(s\) could not be sized'
    }
}

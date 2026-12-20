#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the cache version status and reason.

.DESCRIPTION
    A cached version is a removal candidate, the current installed version, or protected. The
    reason names who protects it, including the seat agent id and process id for a running seat.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Get-KeeperCacheVersionStatus.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'Groundskeeper.psd1') -Force -ErrorAction Stop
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
}

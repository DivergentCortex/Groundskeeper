
#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the catalog path expander and the package tool folder lookup.

.DESCRIPTION
    Proves a catalog path expands to a full path, an unset environment variable is reported and not
    guessed, and a tool rule finds its folder from the program first, then the environment, then the
    default, with the suffix added and a non-path answer refused.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Resolve-KeeperToolFolder.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module DivergentCortex.Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'DivergentCortex.Groundskeeper.psd1') -Force -ErrorAction Stop
    $script:Shell = (Get-Process -Id $PID).Path
}

Describe 'Expand-KeeperCatalogPath' {
    It 'expands the home marker and drops the trailing separator' {
        InModuleScope DivergentCortex.Groundskeeper {
            $home1 = Expand-KeeperCatalogPath -Text '~/.cache/pip/'
            $home1.Success | Should -BeTrue
            $home1.Path | Should -Be ([System.IO.Path]::GetFullPath((Join-Path $HOME '.cache/pip')).TrimEnd('/', '\'))
        }
    }
    It 'reports an unset environment variable and an empty path instead of guessing' {
        InModuleScope DivergentCortex.Groundskeeper {
            $unset = Expand-KeeperCatalogPath -Text '%KEEPER_TEST_NOT_SET_VARIABLE%/x'
            $unset.Success | Should -BeFalse
            $unset.Reason | Should -Be 'UnsetVariable'
            (Expand-KeeperCatalogPath -Text '').Reason | Should -Be 'Empty'
        }
    }
}

Describe 'Resolve-KeeperToolFolder' {
    It 'takes the folder the tool prints and adds the suffix' {
        $folder = Join-Path $TestDrive 'tool-root'
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Shell = $script:Shell; Folder = $folder } {
            param($Shell, $Folder)
            $rule = @{ Id = 'FakeTool'; Command = $Shell; Arguments = @('-NoProfile', '-Command', "Write-Output '$Folder'"); Environment = @(); Suffix = '_cache'; Default = '~/.keeper-none' }
            $found = Resolve-KeeperToolFolder -Rule $rule
            $found.Success | Should -BeTrue
            $found.Source | Should -Be 'Command'
            $found.Folder | Should -Be ([System.IO.Path]::GetFullPath((Join-Path $Folder '_cache')))
        }
    }
    It 'reads the line named by Parse when the tool prints several folders' {
        $first = Join-Path $TestDrive 'first'
        $second = Join-Path $TestDrive 'second'
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Shell = $script:Shell; First = $first; Second = $second } {
            param($Shell, $First, $Second)
            $script = "Write-Output 'http-cache: $First'; Write-Output 'global-packages: $Second'"
            $rule = @{ Id = 'FakeNuGet'; Command = $Shell; Arguments = @('-NoProfile', '-Command', $script); Parse = 'global-packages'; Environment = @(); Suffix = ''; Default = '~/.keeper-none' }
            $found = Resolve-KeeperToolFolder -Rule $rule
            $found.Folder | Should -Be ([System.IO.Path]::GetFullPath($Second))
        }
    }
    It 'falls back to the environment variable and then to the default when the program is not installed' {
        $folder = Join-Path $TestDrive 'from-environment'
        $env:KEEPER_TEST_TOOL_HOME = $folder
        try {
            InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Folder = $folder } {
                param($Folder)
                $rule = @{ Id = 'NoProgram'; Command = 'keeper-no-such-program'; Arguments = @(); Environment = @('KEEPER_TEST_TOOL_HOME'); Suffix = 'registry/cache'; Default = '~/.keeper-none' }
                $viaEnvironment = Resolve-KeeperToolFolder -Rule $rule
                $viaEnvironment.Source | Should -Be 'Environment'
                $viaEnvironment.Folder | Should -Be ([System.IO.Path]::GetFullPath((Join-Path $Folder 'registry/cache')))
            }
        }
        finally { Remove-Item Env:\KEEPER_TEST_TOOL_HOME -ErrorAction SilentlyContinue }
        InModuleScope DivergentCortex.Groundskeeper {
            $rule = @{ Id = 'NoProgram'; Command = 'keeper-no-such-program'; Arguments = @(); Environment = @('KEEPER_TEST_TOOL_HOME'); Suffix = ''; Default = '~/.keeper-none' }
            $viaDefault = Resolve-KeeperToolFolder -Rule $rule
            $viaDefault.Source | Should -Be 'Default'
            $viaDefault.Folder | Should -Be ([System.IO.Path]::GetFullPath((Join-Path $HOME '.keeper-none')))
        }
    }
    It 'ignores an answer that is not a full path' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Shell = $script:Shell } {
            param($Shell)
            $rule = @{ Id = 'BadAnswer'; Command = $Shell; Arguments = @('-NoProfile', '-Command', "Write-Output 'off'"); Environment = @(); Suffix = ''; Default = '~/.keeper-none' }
            $found = Resolve-KeeperToolFolder -Rule $rule
            $found.Source | Should -Be 'Default'
        }
    }
}

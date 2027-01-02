
#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the storage catalog loader.

.DESCRIPTION
    Reads the shipped catalog and proves every section loads with no rejected entry, then writes
    small catalogs under TestDrive and proves a bad Group, an Investigate entry that is not Mode
    None, a non-string Volatility or Cleaner, an Id used in two sections, a rule without what it
    works from and a non-numeric Review setting are each refused or ignored by name.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Read-KeeperCatalog.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Get-Module DivergentCortex.Groundskeeper | Remove-Module -Force -ErrorAction Stop
    Import-Module (Join-Path $script:ModuleRoot 'DivergentCortex.Groundskeeper.psd1') -Force -ErrorAction Stop
}

Describe 'Catalog ancestor validation' {
    It 'omits a chosen path when its parent cannot be inspected' {
        InModuleScope DivergentCortex.Groundskeeper {
            $parent = Join-Path $TestDrive 'catalog-parent'
            $leaf = Join-Path $parent 'cache'
            $null = New-Item -Path $leaf -ItemType Directory -Force -ErrorAction Stop
            $entry = @{ Id = 'sample'; Name = 'sample'; Group = 'Chosen'; Platform = 'Any'; Mode = 'Contents'; Path = @($leaf) }
            $catalog = [pscustomobject]@{ Item = @($entry); ToolRule = @(); ChildRule = @() }
            @(Get-KeeperCatalogPlace -Catalog $catalog).Count | Should -Be 1
            Mock Get-Item { $null } -ParameterFilter { $LiteralPath -eq $parent }
            @(Get-KeeperCatalogPlace -Catalog $catalog).Count | Should -Be 0
            Should -Invoke Get-Item -ParameterFilter { $LiteralPath -eq $parent }
        }
    }
}

Describe 'Read-KeeperCatalog' {
    It 'loads every section of the shipped catalog with nothing rejected' {
        InModuleScope DivergentCortex.Groundskeeper {
            $catalog = Read-KeeperCatalog
            $catalog.Success | Should -BeTrue
            $catalog.Rejected.Count | Should -Be 0
            $catalog.Item.Count | Should -BeGreaterThan 0
            $catalog.ToolRule.Count | Should -BeGreaterThan 0
            $catalog.NameRule.Count | Should -BeGreaterThan 0
            $catalog.MarkerRule.Count | Should -BeGreaterThan 0
            $catalog.ChildRule.Count | Should -BeGreaterThan 0
            $catalog.Review.ContainerShare | Should -Be 0.5
        }
    }

    It 'reports a missing catalog and an unreadable one by reason' {
        $bad = Join-Path $TestDrive 'bad.psd1'
        Set-Content -LiteralPath $bad -Value '@{ Items = @( '
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Missing = (Join-Path $TestDrive 'none.psd1'); Bad = $bad } {
            param($Missing, $Bad)
            (Read-KeeperCatalog -CatalogPath $Missing).Reason | Should -Be 'CatalogMissing'
            (Read-KeeperCatalog -CatalogPath $Bad).Reason | Should -Be 'CatalogUnreadable'
        }
    }

    It 'refuses entries whose group, mode or optional text is wrong and keeps the good ones' {
        $path = Join-Path $TestDrive 'strict.psd1'
        Set-Content -LiteralPath $path -Value @"
@{
  Items = @(
    @{ Id = 'Good'; Name = 'Good'; Group = 'Safe'; Mode = 'Contents'; Platform = 'Any'; Path = @('~/good'); Volatility = 'grows'; Cleaner = 'tool clean' }
    @{ Id = 'OldGroup'; Name = 'Old'; Group = 'Your call'; Mode = 'None'; Platform = 'Any'; Path = @('~/old') }
    @{ Id = 'RemovableInvestigate'; Name = 'R'; Group = 'Investigate'; Mode = 'Contents'; Platform = 'Any'; Path = @('~/r') }
    @{ Id = 'ListVolatility'; Name = 'V'; Group = 'Safe'; Mode = 'Contents'; Platform = 'Any'; Path = @('~/v'); Volatility = @('a', 'b') }
    @{ Id = 'ListCleaner'; Name = 'C'; Group = 'Safe'; Mode = 'Contents'; Platform = 'Any'; Path = @('~/c'); Cleaner = 5 }
    @{ Id = 'Good'; Name = 'Twice'; Group = 'Safe'; Mode = 'Contents'; Platform = 'Any'; Path = @('~/twice') }
  )
  NameRules = @(
    @{ Id = 'NoNames'; Name = 'N'; Group = 'Investigate'; Mode = 'None'; Names = @() }
  )
  ToolRules = @(
    @{ Id = 'NoSource'; Name = 'T'; Group = 'Safe'; Mode = 'Contents'; Command = ''; Environment = @() }
  )
  Review = @{ ContainerShare = 0.25; StaleDays = 'many' }
}
"@
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Path = $path } {
            param($Path)
            $catalog = Read-KeeperCatalog -CatalogPath $Path
            $catalog.Success | Should -BeFalse
            $catalog.Reason | Should -Be 'EntryRejected'
            @($catalog.Item | ForEach-Object { $_['Id'] }) | Should -Be @('Good')
            ($catalog.Rejected | Sort-Object) | Should -Be (@('Good', 'ListCleaner', 'ListVolatility', 'NoNames', 'NoSource', 'OldGroup', 'RemovableInvestigate') | Sort-Object)
            $catalog.Review.ContainerShare | Should -Be 0.25
            $catalog.Review.StaleDays | Should -Be 180
        }
    }
}

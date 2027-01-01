

#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for looking inside one place with Get-Groundskeeper -Investigate.

.DESCRIPTION
    Builds a small folder tree under TestDrive and proves the overview, the largest sub-folders in size
    order, the files directly in the folder, the largest files, the biggest kinds of file, a place found
    by name from supplied finder records, and the answer for text that matches nothing.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Get-KeeperInvestigation.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module DivergentCortex.Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'DivergentCortex.Groundskeeper.psd1') -Force -ErrorAction Stop

    function New-Payload {
        param([string]$Folder, [int]$Bytes, [string]$Name = 'data.bin')
        $null = New-Item -ItemType Directory -Path $Folder -Force
        [System.IO.File]::WriteAllBytes((Join-Path $Folder $Name), [byte[]]::new($Bytes))
    }

    $mebi = 1048576
    $base = Join-Path $TestDrive 'inside'
    New-Payload -Folder (Join-Path $base 'big') -Bytes (4 * $mebi) -Name 'model.safetensors'
    New-Payload -Folder (Join-Path $base 'small') -Bytes (2 * $mebi) -Name 'notes.txt'
    New-Payload -Folder $base -Bytes (3 * $mebi) -Name 'loose.log'
    $script:Base = [System.IO.Path]::GetFullPath($base)
}

Describe 'Get-Groundskeeper -Investigate' {
    BeforeAll {
        $script:Record = @(Get-Groundskeeper -Investigate $script:Base -Top 5)
    }

    It 'returns an overview first that names the folder and counts its files' {
        $script:Record.Count | Should -BeGreaterThan 3
        $script:Record[0].Status | Should -Be 'Overview'
        $script:Record[0].SizeBytes | Should -BeGreaterOrEqual (9 * 1048576)
        $script:Record[0].Why | Should -BeLike '*3 file(s)*'
    }

    It 'lists the sub-folders largest first with their share' {
        $folder = @($script:Record | Where-Object { $_.Group -eq 'Folder' -and $_.Name -in 'big', 'small' })
        @($folder | ForEach-Object { $_.Name }) | Should -Be @('big', 'small')
        $folder[0].Status | Should -BeLike '*% of it'
    }

    It 'lists the files that sit directly in the folder' {
        $own = @($script:Record | Where-Object { $_.Name -eq '(files directly in it)' })
        $own.Count | Should -Be 1
        $own[0].SizeBytes | Should -BeGreaterOrEqual (3 * 1048576)
    }

    It 'lists the largest files with their kind' {
        $file = @($script:Record | Where-Object { $_.Group -eq 'File' })
        $file.Count | Should -Be 3
        $file[0].Name | Should -BeLike '*model.safetensors'
        $file[0].Status | Should -Be '.safetensors'
    }

    It 'lists the biggest kinds of file' {
        $kind = @($script:Record | Where-Object { $_.Group -eq 'Kind' })
        $kind.Count | Should -Be 3
        $kind[0].Name | Should -Be '.safetensors'
    }

    It 'carries the type names the table view reads' {
        $script:Record[0].PSObject.TypeNames | Should -Contain 'Groundskeeper.StorageRow'
        $script:Record[0].PSObject.TypeNames | Should -Contain 'Groundskeeper.Investigation'
    }
}

Describe 'Get-KeeperInvestigation by name' {
    It 'finds a place by words from its name in supplied finder records' {
        $outcome = InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Base = $script:Base } {
            param($Base)
            $finding = @([pscustomobject]@{ RecordType = 'StorageFinding'; Name = 'Model library'; Id = 'ModelLibrary'; Path = $Base; PathList = @($Base); Why = 'Models that are downloaded again.' })
            Get-KeeperInvestigation -Target 'library' -Finding $finding
        }
        $outcome.Success | Should -BeTrue
        $outcome.Matched | Should -Contain 'Model library'
        $outcome.Record[0].Why | Should -BeLike '*Models that are downloaded again.*'
    }

    It 'says so when the text matches no folder or place' {
        $outcome = InModuleScope DivergentCortex.Groundskeeper {
            Get-KeeperInvestigation -Target 'no-such-place-anywhere' -Finding @()
        }
        $outcome.Success | Should -BeFalse
        $outcome.Reason | Should -Be 'NoMatch'
        @($outcome.Record).Count | Should -Be 0
    }
}

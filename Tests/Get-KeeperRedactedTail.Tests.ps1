#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the log tail cleaner.

.DESCRIPTION
    Proves that line breaks collapse, credentials are redacted, ordinary paths survive and long
    text keeps only its end.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Get-KeeperRedactedTail.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'Groundskeeper.psd1') -Force -ErrorAction Stop
}

Describe 'Get-KeeperRedactedTail' {
    It 'returns an empty string for null, empty and blank text' {
        InModuleScope Groundskeeper {
            Get-KeeperRedactedTail -Text $null | Should -Be ''
            Get-KeeperRedactedTail -Text '' | Should -Be ''
            Get-KeeperRedactedTail -Text "  `n " | Should -Be ''
        }
    }

    It 'turns line breaks and runs of white space into single spaces' {
        InModuleScope Groundskeeper {
            Get-KeeperRedactedTail -Text "first line`r`n  second   line`n" | Should -Be 'first line second line'
        }
    }

    It 'redacts the value after a credential name' {
        InModuleScope Groundskeeper {
            Get-KeeperRedactedTail -Text 'using api_key=abc123 and PASSWORD: hunter2' | Should -Be 'using api_key=<redacted> and PASSWORD=<redacted>'
            Get-KeeperRedactedTail -Text 'OPENAI_TOKEN=sk-live-1234' | Should -Be 'OPENAI_TOKEN=<redacted>'
        }
    }

    It 'redacts a bearer credential' {
        InModuleScope Groundskeeper {
            Get-KeeperRedactedTail -Text 'header Authorization failed with Bearer eyJhbGciOi.payload.sig' | Should -Be 'header Authorization failed with Bearer <redacted>'
        }
    }

    It 'redacts an unbroken run of 32 or more key characters and leaves paths readable' {
        InModuleScope Groundskeeper {
            $key = 'A1b2C3d4E5f6G7h8I9j0K1l2M3n4O5p6Q7'
            Get-KeeperRedactedTail -Text "key $key seen" | Should -Be 'key <redacted> seen'
            Get-KeeperRedactedTail -Text 'reading /opt/tools/plugins/cache/market/plugin failed' |
                Should -Be 'reading /opt/tools/plugins/cache/market/plugin failed'
        }
    }

    It 'keeps only the last characters of long text behind an ellipsis' {
        InModuleScope Groundskeeper {
            $text = ('word ' * 200) + 'the end'
            $tail = Get-KeeperRedactedTail -Text $text -MaxLength 20
            $tail.Length | Should -Be 23
            $tail | Should -Match '^\.\.\..*the end$'
        }
    }
}

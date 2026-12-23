# shared cases keep every language logger identical

BeforeDiscovery {
    # 5.1 sends a json array as one object
    $parsed = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'redaction_cases.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $RedactionCases = foreach ($case in $parsed) {
        @{ Name = $case.name; InputText = $case.input; Expected = $case.expected }
    }
}

BeforeAll {
    $moduleRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $moduleRoot 'DivergentCortex.Witness.psd1') -Force -ErrorAction Stop
    $script:WitnessModule = Get-Module DivergentCortex.Witness
}

Describe 'ConvertTo-WitnessRedactedText' {
    It 'redacts: <Name>' -ForEach $RedactionCases {
        $actual = & $script:WitnessModule { param($text) ConvertTo-WitnessRedactedText -Text $text } $InputText
        $actual | Should -BeExactly $Expected
    }

    It 'redacts a 200000 character unbroken run in under 2000 ms' {
        $longRun = 'a' * 200000
        $timer = [System.Diagnostics.Stopwatch]::StartNew()
        $null = & $script:WitnessModule { param($text) ConvertTo-WitnessRedactedText -Text $text } $longRun
        $timer.Stop()
        $timer.Elapsed.TotalMilliseconds | Should -BeLessThan 2000
    }

    It 'withholds the text instead of throwing when a pattern fails' {
        # a timeout pattern forces the failure path
        $actual = & $script:WitnessModule {
            param($text)
            # the first call builds the patterns
            $null = ConvertTo-WitnessRedactedText -Text 'warm up'
            $saved = $script:WitnessSecretValueRegex
            $savedPath = $script:WitnessLogFilePath
            $script:WitnessLogFilePath = $null
            try {
                $script:WitnessSecretValueRegex = [regex]::new('(a+)+$', [System.Text.RegularExpressions.RegexOptions]::None, [System.TimeSpan]::FromMilliseconds(1))
                ConvertTo-WitnessRedactedText -Text $text
            }
            finally {
                $script:WitnessSecretValueRegex = $saved
                $script:WitnessLogFilePath = $savedPath
            }
        } (('a' * 40) + 'b')
        $actual | Should -BeExactly '[REDACTION FAILED]'
    }
}

Describe 'Write-Log redaction in the log file' {
    BeforeAll {
        # assembled here so the source holds no token
        $script:Token = 'ghp_' + 'A1b2C3d4E5f6G7h8I9j0'
        $script:LogPath = Join-Path $TestDrive 'redact.log'
        Initialize-Log -LogFilePath $script:LogPath -ScriptName 'RedactionTest' -Version '1.0' 6>$null
        Write-Log -Message "pushing with $script:Token to https://bob:hunter2hunter2@host/r.git" -Severity Info -WriteBackToHost:$false
        $script:Content = Get-Content -LiteralPath $script:LogPath -Raw -Encoding UTF8
    }

    It 'leaves neither the token nor the password in the file' {
        $script:Content.Contains($script:Token) | Should -BeFalse
        $script:Content.Contains('hunter2hunter2') | Should -BeFalse
    }

    It 'writes the redacted message on the log line' {
        $script:Content.Contains('<![LOG[pushing with [REDACTED] to https://bob:[REDACTED]@host/r.git]LOG]!>') | Should -BeTrue
    }
}

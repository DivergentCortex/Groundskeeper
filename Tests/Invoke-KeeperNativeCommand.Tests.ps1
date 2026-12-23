#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the bounded provider command runner.

.DESCRIPTION
    Fixture shell scripts stand in for provider programs, so nothing real is queried. The
    hanging fixture proves the wait is bounded and the program is ended.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Invoke-KeeperNativeCommand.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'Groundskeeper.psd1') -Force -ErrorAction Stop

    $script:Run = {
        param([string]$Body, [int]$Timeout = 20, [hashtable]$Environment = @{}, [string[]]$Arguments = @())
        $fake = Join-Path $TestDrive ('fake-' + [guid]::NewGuid().ToString('N'))
        [System.IO.File]::WriteAllText($fake, "#!/bin/sh`n$Body`n")
        $null = & chmod +x $fake
        InModuleScope Groundskeeper -Parameters @{ Fake = $fake; Timeout = $Timeout; Environment = $Environment; Arguments = $Arguments } -ScriptBlock {
            param($Fake, $Timeout, $Environment, $Arguments)
            Invoke-KeeperNativeCommand -FilePath $Fake -ArgumentList $Arguments -Environment $Environment -TimeoutSeconds $Timeout -Label 'fixture program'
        }
    }
}

Describe 'Invoke-KeeperNativeCommand' -Skip:($IsWindows -eq $true) {
    It 'returns the output and a zero exit code for a program that finishes' {
        $result = & $script:Run "printf '%s' 'hello'"
        $result.Success | Should -BeTrue
        $result.ExitCode | Should -Be 0
        $result.StandardOutput | Should -Be 'hello'
        $result.TimedOut | Should -BeFalse
        $result.Reason | Should -BeNullOrEmpty
    }

    It 'keeps standard error apart from standard output' {
        $result = & $script:Run "printf '%s' 'out'; printf '%s' 'err' 1>&2"
        $result.StandardOutput | Should -Be 'out'
        $result.StandardError | Should -Be 'err'
    }

    It 'reports a non-zero exit as a failure with the native exit code' {
        $result = & $script:Run 'exit 3'
        $result.Success | Should -BeFalse
        $result.ExitCode | Should -Be 3
        $result.Reason | Should -Be 'NativeCommandFailed'
        $result.TimedOut | Should -BeFalse
    }

    It 'gives the program a closed standard input so one that reads it does not wait on the terminal' {
        $result = & $script:Run 'cat >/dev/null; printf eof' -Timeout 5
        $result.Success | Should -BeTrue
        $result.StandardOutput | Should -Be 'eof'
        $result.TimedOut | Should -BeFalse
    }

    It 'passes each argument to the program unsplit' {
        $result = & $script:Run 'printf "%s|" "$@"' -Arguments @('plugin', 'two words', '--json')
        $result.StandardOutput | Should -Be 'plugin|two words|--json|'
    }

    It 'sets the environment for the program only' {
        $result = & $script:Run 'printf "%s" "$KEEPER_TEST_HOME"' -Environment @{ KEEPER_TEST_HOME = '/tmp/provider-home' }
        $result.StandardOutput | Should -Be '/tmp/provider-home'
        [Environment]::GetEnvironmentVariable('KEEPER_TEST_HOME') | Should -BeNullOrEmpty
    }

    It 'ends a program that does not finish within the limit' {
        $result = & $script:Run 'exec sleep 30' -Timeout 1
        $result.Success | Should -BeFalse
        $result.TimedOut | Should -BeTrue
        $result.Reason | Should -Be 'NativeCommandTimedOut'
        $result.ExitCode | Should -Be 258
        $result.ElapsedMilliseconds | Should -BeLessThan 10000
    }

    It 'reports a program that cannot start as a failure' {
        $result = InModuleScope Groundskeeper {
            Invoke-KeeperNativeCommand -FilePath (Join-Path $TestDrive 'no-such-program') -TimeoutSeconds 5 -Label 'missing program'
        }
        $result.Success | Should -BeFalse
        $result.Reason | Should -Be 'NativeCommandNotStarted'
        $result.TimedOut | Should -BeFalse
    }

    It 'gives up on a program that exits but leaves a child holding its output open' {
        $result = & $script:Run 'sleep 5 &' -Timeout 1
        $result.Success | Should -BeFalse
        $result.TimedOut | Should -BeTrue
        $result.Reason | Should -Be 'NativeCommandTimedOut'
        $result.ElapsedMilliseconds | Should -BeLessThan 4500
    }

    It 'says the program was ended when it was still running at the limit' {
        Mock Write-Log -ModuleName Groundskeeper {}
        $null = & $script:Run 'exec sleep 30' -Timeout 1
        Should -Invoke Write-Log -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
            $Severity -eq 'Info' -and $Message -match "was ended after \d+ ms$"
        }
        Should -Invoke Write-Log -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
            $Severity -eq 'Warning' -and $Message -match 'gave up after \d+ ms and the program was ended; it had written no output$'
        }
    }

    It 'keeps what a program wrote before it hung and shows the tail of its standard error' {
        Mock Write-Log -ModuleName Groundskeeper {}
        $result = & $script:Run "printf '%s' 'half'; printf '%s' 'starting up then waiting' 1>&2; exec sleep 30" -Timeout 1
        $result.TimedOut | Should -BeTrue
        $result.StandardOutput | Should -Be 'half'
        $result.StandardError | Should -Be 'starting up then waiting'
        Should -Invoke Write-Log -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
            $Severity -eq 'Warning' -and $Message -match "stderr tail: 'starting up then waiting'$"
        }
    }

    It 'falls back to the tail of standard output when a hung program wrote nothing to standard error' {
        Mock Write-Log -ModuleName Groundskeeper {}
        $null = & $script:Run "printf '%s' 'only stdout'; exec sleep 30" -Timeout 1
        Should -Invoke Write-Log -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
            $Severity -eq 'Warning' -and $Message -match "stderr was empty, stdout tail: 'only stdout'$"
        }
    }

    It 'leaves credentials out of the logged tail while the result keeps the raw text' {
        Mock Write-Log -ModuleName Groundskeeper {}
        $result = & $script:Run "printf '%s' 'login api_key=hunter2hunter2 Bearer abc.def.ghi' 1>&2; exec sleep 30" -Timeout 1
        $result.StandardError | Should -Match 'hunter2hunter2'
        Should -Invoke Write-Log -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
            $Severity -eq 'Warning' -and $Message -match 'api_key=<redacted>' -and $Message -match 'Bearer <redacted>' -and $Message -notmatch 'hunter2hunter2'
        }
    }

    It 'shows the standard error tail when a program exits with a failure' {
        Mock Write-Log -ModuleName Groundskeeper {}
        $null = & $script:Run "printf '%s' 'plugin store is locked' 1>&2; exit 3" -Timeout 5
        Should -Invoke Write-Log -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
            $Severity -eq 'Warning' -and $Message -match "exited with 3 after \d+ ms; stderr tail: 'plugin store is locked'$"
        }
    }

    It 'says it left alone a program that had already exited while a child held its output' {
        Mock Write-Log -ModuleName Groundskeeper {}
        $null = & $script:Run 'sleep 5 &' -Timeout 1
        Should -Invoke Write-Log -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
            $Severity -eq 'Warning' -and $Message -match 'gave up after \d+ ms and the program was left alone'
        }
        Should -Invoke Write-Log -ModuleName Groundskeeper -Times 0 -Exactly -ParameterFilter { $Message -match 'was ended after' }
    }

    It 'records the start, the handle release and no failure for a program that finishes' {
        Mock Write-Log -ModuleName Groundskeeper {}
        $null = & $script:Run 'printf done' -Timeout 5
        Should -Invoke Write-Log -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter { $Severity -eq 'Verbose' -and $Message -match "^'.*' started$" }
        Should -Invoke Write-Log -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter { $Severity -eq 'Verbose' -and $Message -match '^Released the process handle' }
        Should -Invoke Write-Log -ModuleName Groundskeeper -Times 0 -Exactly -ParameterFilter { $Severity -in 'Warning', 'Error' }
    }

    It 'names the elapsed time in the warning for a program that cannot start' {
        Mock Write-Log -ModuleName Groundskeeper {}
        $null = InModuleScope Groundskeeper {
            Invoke-KeeperNativeCommand -FilePath (Join-Path $TestDrive 'no-such-program') -TimeoutSeconds 5 -Label 'missing program'
        }
        Should -Invoke Write-Log -ModuleName Groundskeeper -Times 1 -Exactly -ParameterFilter {
            $Severity -eq 'Warning' -and $Message -match "'missing program' could not run .* after \d+ ms"
        }
    }
}

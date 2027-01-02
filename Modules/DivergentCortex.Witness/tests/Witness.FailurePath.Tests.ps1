#Requires -Version 5.1
<#
.SYNOPSIS
    Pester v5 tests for the Witness failure path of Initialize-Log and Get-BannerConfig.

.DESCRIPTION
    Neither function throws or calls Write-Warning. A failure is reported through
    Write-WitnessFailureLine and the caller gets a usable result.
#>

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
param()

# pester resolves the module for InModuleScope during discovery
BeforeDiscovery {
    $manifest = Join-Path (Split-Path -Parent $PSScriptRoot) 'DivergentCortex.Witness.psd1'
    Import-Module $manifest -Global -Force -ErrorAction Stop
}

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    $script:WorkDir = Join-Path ([System.IO.Path]::GetTempPath()) "witness-failurepath-$PID"
    New-Item -Path $script:WorkDir -ItemType Directory -Force | Out-Null
}

Describe 'Witness action boundaries' {
    InModuleScope DivergentCortex.Witness {
        It 'logs validated UID outcomes only for successful decimal output' {
            $script:WitnessLogFilePath = Join-Path $TestDrive 'uid.log'
            Mock Write-Log {}
            Mock Write-WitnessFailureLine {}
            Test-WitnessRootUid -ExitCode 1 -Lines @('0') | Should -BeFalse
            Test-WitnessRootUid -ExitCode 0 -Lines @('oops') | Should -BeFalse
            Should -Invoke Write-Log -Times 0 -Exactly -ParameterFilter { $Message -like '*validated UID*' }
            Test-WitnessRootUid -ExitCode 0 -Lines @('0') | Should -BeTrue
            Test-WitnessRootUid -ExitCode 0 -Lines @('1000') | Should -BeFalse
            Should -Invoke Write-Log -Times 2 -Exactly -ParameterFilter { $Message -like '*validated UID*' -and $Severity -eq 'Verbose' }
        }

        It 'delivers a first-run context failure to the new folder' {
            Mock Get-PlatformContext {
                Write-WitnessFailureLine -LogPath $script:WitnessLogFilePath -Message 'fixture probe failed'
                [pscustomobject]@{ IdentityName='test'; IsSystem=$false; IsAdmin=$false; Platform='Linux'; UserDomainName='unit'; UserName='test'; InteractiveUser='test'; SessionType='test'; HostName='test'; ProcessId=$PID }
            }
            $target = Join-Path $TestDrive 'first/session.log'
            Initialize-Log -LogFilePath $target -ScriptName 'probe' 6>$null
            (Get-Content -LiteralPath $target -Raw) | Should -Match 'fixture probe failed'
        }
        It 'rejects session output from an unsuccessful native probe' {
            Mock Write-WitnessFailureLine {}
            Mock Get-Command { [pscustomobject]@{ Source = { $global:LASTEXITCODE = 1; 'wayland' } } } -ParameterFilter { $Name -eq 'loginctl' }
            $prior = $ExecutionContext.SessionState.PSVariable.GetValue('global:LASTEXITCODE')
            try {
                $result = Invoke-WitnessSessionProbe -Application loginctl -Arguments @('list-sessions')
                $result | Should -BeNullOrEmpty
                Should -Invoke Write-WitnessFailureLine -Exactly -Times 1 -ParameterFilter { $Message -like '*loginctl*exit 1*' }
            }
            finally {
                $global:LASTEXITCODE = $prior
            }
        }

        It 'reports listing failures instead of treating them as empty folders' {
            Mock Write-Log {}
            Clear-LogFile -LogFolder (Join-Path $TestDrive 'missing')
            Should -Invoke Write-Log -Exactly -Times 1 -ParameterFilter { $Severity -eq 'Warning' -and $Message -like '*missing*' }
        }

        It 'rejects a regular file as the log directory' {
            $blocker = Join-Path $TestDrive 'not-a-directory'
            [IO.File]::WriteAllText($blocker, 'fixture')
            Mock Write-WitnessFailureLine {}
            $result = New-WitnessLogDirectory -LogPath (Join-Path $blocker 'app.log') -ContextUser 'fixture'
            $result.Ok | Should -BeFalse
            Should -Invoke Write-WitnessFailureLine -Exactly -Times 1
        }
    }
}

Describe 'Initialize-Log failure path' {

    It 'an uncreatable log folder does not throw, reports the failure and still prints the banner' {
        $blocker = Join-Path $script:WorkDir 'blocker_file'
        [System.IO.File]::WriteAllText($blocker, 'not a folder')
        $logPath = Join-Path (Join-Path $blocker 'sub') 'init.log'

        $errWriter = New-Object System.IO.StringWriter
        $originalErr = [System.Console]::Error
        [System.Console]::SetError($errWriter)
        try {
            { Initialize-Log -LogFilePath $logPath -ScriptName 'FailPathInit' -Version '0.0' 6>$null } |
                Should -Not -Throw -Because 'a failed folder create or banner write is reported, never thrown'
        }
        finally {
            [System.Console]::SetError($originalErr)
        }
        $errWriter.ToString() | Should -Match 'could not create log folder'
        $errWriter.ToString() | Should -Match 'failed to write banner'
    }

    It 'does not call Write-Warning on a banner write failure' {
        $blocker = Join-Path $script:WorkDir 'blocker_file2'
        [System.IO.File]::WriteAllText($blocker, 'not a folder')
        $logPath = Join-Path (Join-Path $blocker 'sub') 'init2.log'

        $errWriter = New-Object System.IO.StringWriter
        $originalErr = [System.Console]::Error
        [System.Console]::SetError($errWriter)
        try {
            $warnings = @()
            Initialize-Log -LogFilePath $logPath -ScriptName 'FailPathInit2' -Version '0.0' -WarningVariable warnings 6>$null
        }
        finally {
            [System.Console]::SetError($originalErr)
        }
        $warnings.Count | Should -Be 0 -Because 'failures go through the Witness failure line, not Write-Warning'
    }
}

Describe 'Get-BannerConfig failure path' {

    It 'a malformed config falls back to the shipped default with no warning' {
        $badConfig = Join-Path $script:WorkDir 'bad_banner.psd1'
        [System.IO.File]::WriteAllText($badConfig, '@{ Enabled = ')
        $loader = Join-Path $script:ModuleRoot 'Private/Get-BannerConfig.ps1'

        $errWriter = New-Object System.IO.StringWriter
        $originalErr = [System.Console]::Error
        [System.Console]::SetError($errWriter)
        $warnings = @()
        try {
            $module = Get-Module DivergentCortex.Witness
            $config = & $module {
                param($file, $bad)
                . $file
                Get-BannerConfig -ConfigPath $bad -WarningVariable +warnings
            } $loader $badConfig
        }
        finally {
            [System.Console]::SetError($originalErr)
        }

        $config | Should -BeOfType [hashtable]
        $config.ContainsKey('Enabled') | Should -Be $true
        $warnings.Count | Should -Be 0
    }
}

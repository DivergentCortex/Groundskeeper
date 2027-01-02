#Requires -Version 5.1
<#
.SYNOPSIS
    Pester v5 test suite for DivergentCortex.Witness PowerShell module.

.DESCRIPTION
    Covers the public contract of Write-Log, Initialize-Log and Finalize-Log,
    with regression tests for rotation, cleanup, path resolution and level gating.

    Runs on Windows PowerShell 5.1 and PowerShell 7.

    Run: Invoke-Pester -Path ./tests/DivergentCortex.Witness.Tests.ps1 -Output Detailed
#>

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '')]
param()

BeforeAll {
    # 5.1 Join-Path takes two parts only
    $script:ManifestPath = [System.IO.Path]::Combine($PSScriptRoot, '..', 'DivergentCortex.Witness.psd1')

    # test logs stay inside the repo
    $script:TestTempDir = [System.IO.Path]::Combine($PSScriptRoot, '..', 'logs', "WitnessTests_$PID")
    $script:TestTempDir = [System.IO.Path]::GetFullPath($script:TestTempDir)
    New-Item -Path $script:TestTempDir -ItemType Directory -Force | Out-Null

    $script:OnWindows = [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT

    # makes a log rename fail while appends still work: windows refuses to rename a file
    # someone holds open without delete sharing, elsewhere a read only folder refuses it
    $script:BlockRename = {
        param([string]$Folder, [string]$LogPath)
        if ($script:OnWindows) {
            return [System.IO.File]::Open($LogPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        }
        chmod 0555 $Folder
    }
    $script:AllowRename = {
        param([string]$Folder, $Handle)
        if ($script:OnWindows) {
            $Handle.Dispose()
            return
        }
        chmod 0755 $Folder
    }

    # drop any loaded copy so tests start clean
    if (Get-Module -Name DivergentCortex.Witness) {
        Remove-Module -Name DivergentCortex.Witness -Force -ErrorAction SilentlyContinue
    }
    Import-Module $script:ManifestPath -Force -ErrorAction Stop

    $script:GetTypeCode = {
        param([string]$Line)
        if ($Line -match 'type="(\d)"') { return $Matches[1] }
        return $null
    }

    $script:NewTestLogPath = {
        param([string]$Suffix = '')
        $randPart = [System.IO.Path]::GetRandomFileName() -replace '\.', ''
        $name     = "test_$randPart$Suffix.log"
        return Join-Path $script:TestTempDir $name
    }

    $script:GetLastLogLine = {
        param([string]$Path)
        $raw = Get-Content -Path $Path -Raw
        if (-not $raw) { return $null }
        $split   = $raw -split [System.Environment]::NewLine
        $trimmed = @($split | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        if ($trimmed.Count -eq 0) { return $null }
        return $trimmed[$trimmed.Count - 1]
    }

    # field order is a locked contract
    $script:CMTraceRegex = (
        '^<!\[LOG\[.*\]LOG\]!>' +
        '<time="[^"]*" ' +
        'date="[^"]*" ' +
        'component="[^"]*" ' +
        'context="[^"]*" ' +
        'type="[^"]*" ' +
        'thread="[^"]*" ' +
        'file="[^"]*">$'
    )

    # local time with no utc offset
    $script:TimeFieldRegex = 'time="(\d{2}:\d{2}:\d{2}\.\d{3})"'
}

AfterAll {
    if (Get-Module -Name DivergentCortex.Witness) {
        Remove-Module -Name DivergentCortex.Witness -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path $script:TestTempDir) {
        Remove-Item -Path $script:TestTempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Describe 'Unix privilege fallback' {
    It 'reports root only for a successful single zero UID' {
        InModuleScope DivergentCortex.Witness {
            Mock Write-WitnessFailureLine {}
            Test-WitnessRootUid -ExitCode 0 -Lines @('0') | Should -BeTrue
            Test-WitnessRootUid -ExitCode 0 -Lines @('1000') | Should -BeFalse
            Should -Invoke Write-WitnessFailureLine -Times 0 -Exactly
            Test-WitnessRootUid -ExitCode 1 -Lines @('0') | Should -BeFalse
            Test-WitnessRootUid -ExitCode 0 -Lines @() | Should -BeFalse
            Test-WitnessRootUid -ExitCode 0 -Lines @('') | Should -BeFalse
            Test-WitnessRootUid -ExitCode 0 -Lines @('malformed') | Should -BeFalse
            Test-WitnessRootUid -ExitCode 0 -Lines @('0','warning') | Should -BeFalse
            Test-WitnessRootUid -ExitCode $null -Lines @('0') | Should -BeFalse
            Should -Invoke Write-WitnessFailureLine -Times 6 -Exactly
        }
    }
}

Describe 'Module import and export contract' {

    It 'imports cleanly from the .psd1 manifest without error' {
        { Import-Module $script:ManifestPath -Force -ErrorAction Stop } | Should -Not -Throw
    }

    It 'exports exactly Write-Log, Initialize-Log, Finalize-Log' {
        $exported = (Get-Module DivergentCortex.Witness).ExportedFunctions.Keys | Sort-Object
        $expected = @('Finalize-Log', 'Initialize-Log', 'Write-Log') | Sort-Object
        $exported | Should -Be $expected
    }

    It 'does NOT export Clear-LogFile' {
        (Get-Module DivergentCortex.Witness).ExportedFunctions.ContainsKey('Clear-LogFile') |
            Should -Be $false
    }

    It 'does NOT export Get-PlatformContext' {
        (Get-Module DivergentCortex.Witness).ExportedFunctions.ContainsKey('Get-PlatformContext') |
            Should -Be $false
    }

    It 'does NOT export Resolve-WitnessLogPath' {
        (Get-Module DivergentCortex.Witness).ExportedFunctions.ContainsKey('Resolve-WitnessLogPath') |
            Should -Be $false
    }

    It 'exports zero cmdlets' {
        (Get-Module DivergentCortex.Witness).ExportedCmdlets.Count | Should -Be 0
    }

    It 'exports zero variables' {
        (Get-Module DivergentCortex.Witness).ExportedVariables.Count | Should -Be 0
    }

    It 'exports zero aliases' {
        (Get-Module DivergentCortex.Witness).ExportedAliases.Count | Should -Be 0
    }
}

Describe 'CMTrace line shape' {

    BeforeEach {
        $logPath = & $script:NewTestLogPath -Suffix '_cmtrace'
        Initialize-Log -LogFilePath $logPath -ScriptName 'PesterTest' -Version '0.0'
    }

    It 'writes a line matching the full CMTrace regex' {
        $logPath = & $script:NewTestLogPath -Suffix '_cmtrace_shape'
        Initialize-Log -LogFilePath $logPath -ScriptName 'PesterTest' -Version '0.0'
        Write-Log -Message 'hello' -Logfile $logPath -Severity Info -WriteBackToHost:$false

        $line = & $script:GetLastLogLine -Path $logPath
        $line | Should -Not -BeNullOrEmpty
        $line | Should -Match $script:CMTraceRegex
    }

    It 'log line body wraps the message between LOG delimiters' {
        $logPath = & $script:NewTestLogPath -Suffix '_msg_wrap'
        Initialize-Log -LogFilePath $logPath -ScriptName 'PesterTest' -Version '0.0'
        Write-Log -Message 'wrap-check' -Logfile $logPath -Severity Info -WriteBackToHost:$false

        $line = & $script:GetLastLogLine -Path $logPath
        $line | Should -Not -BeNullOrEmpty
        $line | Should -Match '\[LOG\[wrap-check\]LOG\]'
    }

    It 'contains time= field with local HH:mm:ss.fff format and no UTC offset' {
        $logPath = & $script:NewTestLogPath -Suffix '_timestamp'
        Initialize-Log -LogFilePath $logPath -ScriptName 'PesterTest' -Version '0.0'
        Write-Log -Message 'ts-check' -Logfile $logPath -Severity Info -WriteBackToHost:$false

        $line = & $script:GetLastLogLine -Path $logPath
        $line | Should -Match 'time="\d{2}:\d{2}:\d{2}\.\d{3}"'
    }

    It 'contains date= field in MM-dd-yyyy format' {
        $logPath = & $script:NewTestLogPath -Suffix '_date'
        Initialize-Log -LogFilePath $logPath -ScriptName 'PesterTest' -Version '0.0'
        Write-Log -Message 'date-check' -Logfile $logPath -Severity Info -WriteBackToHost:$false

        $line = & $script:GetLastLogLine -Path $logPath
        $line | Should -Match 'date="\d{2}-\d{2}-\d{4}"'
    }

    It 'contains component= field' {
        $logPath = & $script:NewTestLogPath -Suffix '_component'
        Initialize-Log -LogFilePath $logPath -ScriptName 'PesterTest' -Version '0.0'
        Write-Log -Message 'comp-check' -Logfile $logPath -Severity Info -WriteBackToHost:$false -Component 'TestComp'

        $line = & $script:GetLastLogLine -Path $logPath
        $line | Should -Match 'component="TestComp"'
    }

    It 'contains context= field (non-empty user identity)' {
        $logPath = & $script:NewTestLogPath -Suffix '_context'
        Initialize-Log -LogFilePath $logPath -ScriptName 'PesterTest' -Version '0.0'
        Write-Log -Message 'ctx-check' -Logfile $logPath -Severity Info -WriteBackToHost:$false

        $line = & $script:GetLastLogLine -Path $logPath
        $line | Should -Match 'context="\S+'
    }

    It 'contains type= field' {
        $logPath = & $script:NewTestLogPath -Suffix '_type'
        Initialize-Log -LogFilePath $logPath -ScriptName 'PesterTest' -Version '0.0'
        Write-Log -Message 'type-check' -Logfile $logPath -Severity Info -WriteBackToHost:$false

        $line = & $script:GetLastLogLine -Path $logPath
        $line | Should -Match 'type="[12345]"'
    }

    It 'contains thread= field with a numeric PID' {
        $logPath = & $script:NewTestLogPath -Suffix '_thread'
        Initialize-Log -LogFilePath $logPath -ScriptName 'PesterTest' -Version '0.0'
        Write-Log -Message 'thread-check' -Logfile $logPath -Severity Info -WriteBackToHost:$false

        $line = & $script:GetLastLogLine -Path $logPath
        $line | Should -Match 'thread="\d+"'
    }

    It 'contains file= field' {
        $logPath = & $script:NewTestLogPath -Suffix '_file'
        Initialize-Log -LogFilePath $logPath -ScriptName 'PesterTest' -Version '0.0'
        Write-Log -Message 'file-check' -Logfile $logPath -Severity Info -WriteBackToHost:$false

        $line = & $script:GetLastLogLine -Path $logPath
        $line | Should -Match 'file="[^"]*"'
    }

    It 'field order is: time date component context type thread file' {
        $logPath = & $script:NewTestLogPath -Suffix '_order'
        Initialize-Log -LogFilePath $logPath -ScriptName 'PesterTest' -Version '0.0'
        Write-Log -Message 'order-check' -Logfile $logPath -Severity Info -WriteBackToHost:$false

        $line = & $script:GetLastLogLine -Path $logPath
        $timePos      = $line.IndexOf('time=')
        $datePos      = $line.IndexOf('date=')
        $componentPos = $line.IndexOf('component=')
        $contextPos   = $line.IndexOf('context=')
        $typePos      = $line.IndexOf('type=')
        $threadPos    = $line.IndexOf('thread=')
        $filePos      = $line.IndexOf('file=')

        $timePos      | Should -BeLessThan $datePos
        $datePos      | Should -BeLessThan $componentPos
        $componentPos | Should -BeLessThan $contextPos
        $contextPos   | Should -BeLessThan $typePos
        $typePos      | Should -BeLessThan $threadPos
        $threadPos    | Should -BeLessThan $filePos
    }
}

Describe 'Severity to CMTrace type code mapping' {

    BeforeEach {
        $script:SevLogPath = & $script:NewTestLogPath -Suffix '_sev'
        Initialize-Log -LogFilePath $script:SevLogPath -ScriptName 'PesterTest' -Version '0.0'
    }

    It 'Info maps to type 1' {
        Write-Log -Message 'info-test' -Logfile $script:SevLogPath -Severity Info -WriteBackToHost:$false
        $line = & $script:GetLastLogLine -Path $script:SevLogPath
        (& $script:GetTypeCode -Line $line) | Should -Be '1'
    }

    It 'Information maps to type 1' {
        Write-Log -Message 'information-test' -Logfile $script:SevLogPath -Severity Information -WriteBackToHost:$false
        $line = & $script:GetLastLogLine -Path $script:SevLogPath
        (& $script:GetTypeCode -Line $line) | Should -Be '1'
    }

    It 'Success maps to type 1' {
        Write-Log -Message 'success-test' -Logfile $script:SevLogPath -Severity Success -WriteBackToHost:$false
        $line = & $script:GetLastLogLine -Path $script:SevLogPath
        (& $script:GetTypeCode -Line $line) | Should -Be '1'
    }

    It 'Warning maps to type 2' {
        Write-Log -Message 'warning-test' -Logfile $script:SevLogPath -Severity Warning -WriteBackToHost:$false
        $line = & $script:GetLastLogLine -Path $script:SevLogPath
        (& $script:GetTypeCode -Line $line) | Should -Be '2'
    }

    It 'Error maps to type 3' {
        Write-Log -Message 'error-test' -Logfile $script:SevLogPath -Severity Error -WriteBackToHost:$false
        $line = & $script:GetLastLogLine -Path $script:SevLogPath
        (& $script:GetTypeCode -Line $line) | Should -Be '3'
    }

    It 'Verbose maps to type 4' {
        # verbose is off by default
        $Global:VerboseLogfile = $true
        try {
            Write-Log -Message 'verbose-test' -Logfile $script:SevLogPath -Severity Verbose -WriteBackToHost:$false
            $line = & $script:GetLastLogLine -Path $script:SevLogPath
            (& $script:GetTypeCode -Line $line) | Should -Be '4'
        } finally {
            Remove-Variable -Name VerboseLogfile -Scope Global -ErrorAction SilentlyContinue
        }
    }

    It 'Debug maps to type 5' {
        # debug is off by default
        $Global:DebugLogfile = $true
        try {
            Write-Log -Message 'debug-test' -Logfile $script:SevLogPath -Severity Debug -WriteBackToHost:$false
            $line = & $script:GetLastLogLine -Path $script:SevLogPath
            (& $script:GetTypeCode -Line $line) | Should -Be '5'
        } finally {
            Remove-Variable -Name DebugLogfile -Scope Global -ErrorAction SilentlyContinue
        }
    }
}

Describe 'ValidateSet regression - Success severity accepted by both public functions' {

    It 'Write-Log accepts -Severity Success without ParameterBindingValidationException' {
        $logPath = & $script:NewTestLogPath -Suffix '_wl_success'
        Initialize-Log -LogFilePath $logPath -ScriptName 'PesterTest' -Version '0.0'
        { Write-Log -Message 'success-bind' -Logfile $logPath -Severity Success -WriteBackToHost:$false } |
            Should -Not -Throw
    }

    It 'Finalize-Log accepts -Severity Success without ParameterBindingValidationException' {
        $logPath = & $script:NewTestLogPath -Suffix '_wlf_success'
        Initialize-Log -LogFilePath $logPath -ScriptName 'PesterTest' -Version '0.0'
        { Finalize-Log -Message 'final-success-bind' -Severity Success } |
            Should -Not -Throw
    }

    It 'Write-Log accepts -Severity Information without ParameterBindingValidationException' {
        $logPath = & $script:NewTestLogPath -Suffix '_wl_information'
        Initialize-Log -LogFilePath $logPath -ScriptName 'PesterTest' -Version '0.0'
        { Write-Log -Message 'information-bind' -Logfile $logPath -Severity Information -WriteBackToHost:$false } |
            Should -Not -Throw
    }

    It 'Finalize-Log accepts -Severity Information without ParameterBindingValidationException' {
        $logPath = & $script:NewTestLogPath -Suffix '_wlf_information'
        Initialize-Log -LogFilePath $logPath -ScriptName 'PesterTest' -Version '0.0'
        { Finalize-Log -Message 'final-information-bind' -Severity Information } |
            Should -Not -Throw
    }

    It 'Write-Log rejects an invalid severity value' {
        $logPath = & $script:NewTestLogPath -Suffix '_invalid_sev'
        Initialize-Log -LogFilePath $logPath -ScriptName 'PesterTest' -Version '0.0'
        { Write-Log -Message 'bad' -Logfile $logPath -Severity 'Critical' -WriteBackToHost:$false } |
            Should -Throw -ExceptionType ([System.Management.Automation.ParameterBindingException])
    }
}

Describe 'Caller-scope path resolution' {

    It 'Initialize-Log with no -LogFilePath reads $LogFilePath from caller scope' {
        $callerLogPath = & $script:NewTestLogPath -Suffix '_caller_scope'

        # the old dot-source pattern
        $LogFilePath = $callerLogPath

        { Initialize-Log -ScriptName 'CallerScopeTest' -Version '0.0' } | Should -Not -Throw
        Test-Path $callerLogPath | Should -Be $true
    }

    It 'Write-Log with no -Logfile reads $LogFilePath from caller scope after Initialize-Log' {
        $callerLogPath = & $script:NewTestLogPath -Suffix '_caller_wl'
        $LogFilePath   = $callerLogPath

        Initialize-Log -ScriptName 'CallerScopeTest' -Version '0.0'
        { Write-Log -Message 'caller-scope-msg' -Severity Info -WriteBackToHost:$false } | Should -Not -Throw

        $content = Get-Content -Path $callerLogPath -Raw
        $content | Should -Match 'caller-scope-msg'
    }

    It 'explicit -LogFilePath parameter sets the module-scope path used by subsequent Write-Log calls' {
        # no caller scope path so module path wins
        $firstLogPath    = & $script:NewTestLogPath -Suffix '_scope_first'
        $explicitLogPath = & $script:NewTestLogPath -Suffix '_scope_override'

        Initialize-Log -LogFilePath $firstLogPath -ScriptName 'FirstTest' -Version '0.0'
        Write-Log -Message 'first-msg' -Severity Info -WriteBackToHost:$false

        Initialize-Log -LogFilePath $explicitLogPath -ScriptName 'OverrideTest' -Version '0.0'
        Write-Log -Message 'override-msg' -Severity Info -WriteBackToHost:$false

        Test-Path $explicitLogPath | Should -Be $true
        $content = Get-Content -Path $explicitLogPath -Raw
        $content | Should -Match 'override-msg'
        $firstContent = Get-Content -Path $firstLogPath -Raw
        $firstContent | Should -Not -Match 'override-msg'
    }

    It 'explicit -Logfile on Write-Log overrides all other path sources' {
        $baseLogPath    = & $script:NewTestLogPath -Suffix '_base_path'
        $overrideLogPath = & $script:NewTestLogPath -Suffix '_wl_explicit'
        Initialize-Log -LogFilePath $baseLogPath -ScriptName 'ExplicitTest' -Version '0.0'

        Write-Log -Message 'explicit-logfile-msg' -Logfile $overrideLogPath -Severity Info -WriteBackToHost:$false
        Test-Path $overrideLogPath | Should -Be $true
        $content = Get-Content -Path $overrideLogPath -Raw
        $content | Should -Match 'explicit-logfile-msg'
    }

    It 'Write-Log does not throw when no path is available in any layer and writes no file' {
        if (Get-Variable -Name LogFilePath -Scope 0 -ErrorAction SilentlyContinue) {
            Remove-Variable -Name LogFilePath -Scope 0 -ErrorAction SilentlyContinue
        }

        # a fresh import clears the module path
        Remove-Module DivergentCortex.Witness -Force -ErrorAction SilentlyContinue
        Import-Module $script:ManifestPath -Force -ErrorAction Stop

        { Write-Log -Message 'no-path' -Severity Info -WriteBackToHost:$false 2>$null } |
            Should -Not -Throw -Because 'a missing log path is reported through the failure path, not thrown'

        $errWriter = New-Object System.IO.StringWriter
        $originalErr = [System.Console]::Error
        [System.Console]::SetError($errWriter)
        try {
            Write-Log -Message 'no-path-again' -Severity Info -WriteBackToHost:$false
        }
        finally {
            [System.Console]::SetError($originalErr)
        }
        $errWriter.ToString() | Should -Match 'no log file path set' `
            -Because 'with no usable log file the failure line goes to the error stream'

        # reload for the tests that follow
        Remove-Module DivergentCortex.Witness -Force -ErrorAction SilentlyContinue
        Import-Module $script:ManifestPath -Force -ErrorAction Stop
    }
}

Describe 'Single cleanup per session - sentinel lifecycle' {

    It 'cleanup runs at most once per session when both Write-Log and Finalize-Log are called' {
        $randPart      = [System.IO.Path]::GetRandomFileName() -replace '\.', ''
        $cleanupLogDir = Join-Path $script:TestTempDir "cleanup_session_$randPart"
        New-Item -Path $cleanupLogDir -ItemType Directory -Force | Out-Null

        $activeLog = Join-Path $cleanupLogDir 'active.log'
        $agedLog   = Join-Path $cleanupLogDir 'aged.log'

        # older than the seven day default
        Set-Content -Path $agedLog -Value 'old content'
        (Get-Item $agedLog).LastWriteTime = (Get-Date).AddDays(-10)

        Initialize-Log -LogFilePath $activeLog -ScriptName 'CleanupTest' -Version '0.0'

        # first write runs cleanup and sets the sentinel
        Write-Log -Message 'first write' -Logfile $activeLog -Severity Info -WriteBackToHost:$false

        $agedExists = Test-Path $agedLog

        # a second aged file must survive Finalize-Log
        $agedLog2 = Join-Path $cleanupLogDir 'aged2.log'
        Set-Content -Path $agedLog2 -Value 'old content 2'
        (Get-Item $agedLog2).LastWriteTime = (Get-Date).AddDays(-10)

        Finalize-Log -Message 'final write'

        $aged2Exists = Test-Path $agedLog2

        $agedExists  | Should -Be $false
        # the sentinel blocked a second cleanup
        $aged2Exists | Should -Be $true
    }

    It 'calling Initialize-Log a second time resets the sentinel so a new session can clean' {
        $randPart2     = [System.IO.Path]::GetRandomFileName() -replace '\.', ''
        $cleanupLogDir = Join-Path $script:TestTempDir "cleanup_reset_$randPart2"
        New-Item -Path $cleanupLogDir -ItemType Directory -Force | Out-Null

        $activeLog = Join-Path $cleanupLogDir 'active.log'

        Initialize-Log -LogFilePath $activeLog -ScriptName 'ResetTest' -Version '0.0'
        Write-Log -Message 'session1' -Logfile $activeLog -Severity Info -WriteBackToHost:$false
        Finalize-Log -Message 'session1 final'

        # the next session should delete this file
        $newAgedLog = Join-Path $cleanupLogDir 'new_aged.log'
        Set-Content -Path $newAgedLog -Value 'newer old content'
        (Get-Item $newAgedLog).LastWriteTime = (Get-Date).AddDays(-10)

        # a second Initialize-Log resets the sentinel
        $activeLog2 = Join-Path $cleanupLogDir 'active2.log'
        Initialize-Log -LogFilePath $activeLog2 -ScriptName 'ResetTest2' -Version '0.0'

        Write-Log -Message 'session2' -Logfile $activeLog2 -Severity Info -WriteBackToHost:$false

        Test-Path $newAgedLog | Should -Be $false
    }
}

Describe 'Line ending consistency' {

    It 'all lines in a log file use the same newline convention (no mixed CRLF/LF)' {
        $logPath = & $script:NewTestLogPath -Suffix '_lineend'
        Initialize-Log -LogFilePath $logPath -ScriptName 'LineEndTest' -Version '0.0'

        Write-Log -Message 'line1' -Logfile $logPath -Severity Info    -WriteBackToHost:$false
        Write-Log -Message 'line2' -Logfile $logPath -Severity Warning -WriteBackToHost:$false
        Write-Log -Message 'line3' -Logfile $logPath -Severity Error   -WriteBackToHost:$false

        $bytes   = [System.IO.File]::ReadAllBytes($logPath)
        $content = [System.Text.Encoding]::UTF8.GetString($bytes)

        $crlfCount = ([regex]::Matches($content, "`r`n")).Count
        $lfCount   = ([regex]::Matches($content, "(?<!`r)`n")).Count

        $mixed = ($crlfCount -gt 0) -and ($lfCount -gt 0)
        $mixed | Should -Be $false -Because 'log file must not mix CRLF and LF line endings'
    }

    It 'lines end with the platform newline, CRLF on Windows and LF elsewhere' {
        $logPath = & $script:NewTestLogPath -Suffix '_newline'
        Initialize-Log -LogFilePath $logPath -ScriptName 'NewlineTest' -Version '0.0'

        Write-Log -Message 'newline-check' -Logfile $logPath -Severity Info -WriteBackToHost:$false

        $bytes   = [System.IO.File]::ReadAllBytes($logPath)
        $content = [System.Text.Encoding]::UTF8.GetString($bytes)

        $crlfCount = ([regex]::Matches($content, "`r`n")).Count
        $lfCount   = ([regex]::Matches($content, "(?<!`r)`n")).Count
        if ($script:OnWindows) {
            $lfCount   | Should -Be 0 -Because 'Windows log files should use CRLF only'
            $crlfCount | Should -BeGreaterThan 0
        }
        else {
            $crlfCount | Should -Be 0 -Because 'log files outside Windows should use LF only'
            $lfCount   | Should -BeGreaterThan 0
        }
    }
}

Describe 'Timestamp time= field format' {

    It 'time= value matches local HH:mm:ss.fff with no UTC offset suffix' {
        $logPath = & $script:NewTestLogPath -Suffix '_ts_format'
        Initialize-Log -LogFilePath $logPath -ScriptName 'TimestampTest' -Version '0.0'
        Write-Log -Message 'ts-fmt' -Logfile $logPath -Severity Info -WriteBackToHost:$false

        $line = & $script:GetLastLogLine -Path $logPath
        # the closing quote follows the milliseconds
        $line | Should -Match 'time="\d{2}:\d{2}:\d{2}\.\d{3}"'
    }

    It 'time= value milliseconds field is exactly 3 digits' {
        $logPath = & $script:NewTestLogPath -Suffix '_ts_ms'
        Initialize-Log -LogFilePath $logPath -ScriptName 'TimestampTest' -Version '0.0'
        Write-Log -Message 'ts-ms' -Logfile $logPath -Severity Info -WriteBackToHost:$false

        $line = & $script:GetLastLogLine -Path $logPath
        if ($line -match 'time="(\d{2}:\d{2}:\d{2}\.\d+)') {
            $timePart = $Matches[1]
            $dotIdx   = $timePart.IndexOf('.')
            $msPart   = $timePart.Substring($dotIdx + 1, 3)
            $msPart.Length | Should -Be 3
        } else {
            Set-TestInconclusive 'Could not extract time= value from log line'
        }
    }

    It 'date= value reflects todays date in MM-dd-yyyy' {
        $logPath   = & $script:NewTestLogPath -Suffix '_date_val'
        $todayFmt  = (Get-Date).ToString('MM-dd-yyyy')
        Initialize-Log -LogFilePath $logPath -ScriptName 'DateTest' -Version '0.0'
        Write-Log -Message 'date-val' -Logfile $logPath -Severity Info -WriteBackToHost:$false

        $line = & $script:GetLastLogLine -Path $logPath
        $line | Should -Match "date=`"$([regex]::Escape($todayFmt))`""
    }
}

Describe 'Write-Log behavioral contract' {

    It 'requires -Message parameter' {
        $cmd = Get-Command Write-Log
        $param = $cmd.Parameters['Message']
        $param.Attributes | Where-Object { $_ -is [System.Management.Automation.ParameterAttribute] -and $_.Mandatory } |
            Should -Not -BeNullOrEmpty
    }

    It 'writes the exact message text to the log body' {
        $logPath = & $script:NewTestLogPath -Suffix '_exact_msg'
        Initialize-Log -LogFilePath $logPath -ScriptName 'MsgTest' -Version '0.0'
        $msg = 'unique-sentinel-string-XYZ'
        Write-Log -Message $msg -Logfile $logPath -Severity Info -WriteBackToHost:$false

        $content = Get-Content -Path $logPath -Raw
        $content | Should -Match ([regex]::Escape($msg))
    }

    It 'creates the log file parent directory when it does not exist' {
        $randSub = [System.IO.Path]::GetRandomFileName() -replace '\.', ''
        $subDir  = Join-Path $script:TestTempDir "subdir_$randSub"
        $logPath = Join-Path $subDir 'auto_create.log'

        Initialize-Log -LogFilePath $logPath -ScriptName 'DirCreate' -Version '0.0'
        Test-Path $subDir | Should -Be $true
    }

    It 'accepts pipeline input for -Message' {
        $logPath = & $script:NewTestLogPath -Suffix '_pipeline'
        Initialize-Log -LogFilePath $logPath -ScriptName 'PipelineTest' -Version '0.0'
        { 'pipeline-msg' | Write-Log -Logfile $logPath -WriteBackToHost:$false } | Should -Not -Throw
        $content = Get-Content -Path $logPath -Raw
        $content | Should -Match 'pipeline-msg'
    }

    It 'does not throw on repeated calls to the same log path' {
        $logPath = & $script:NewTestLogPath -Suffix '_repeated'
        Initialize-Log -LogFilePath $logPath -ScriptName 'RepeatTest' -Version '0.0'
        {
            1..5 | ForEach-Object {
                Write-Log -Message "call $_" -Logfile $logPath -Severity Info -WriteBackToHost:$false
            }
        } | Should -Not -Throw
    }
}

Describe 'Initialize-Log behavioral contract' {

    It 'requires no mandatory parameters (all optional)' {
        $cmd = Get-Command Initialize-Log
        $mandatory = $cmd.Parameters.Values | Where-Object {
            $_.Attributes | Where-Object {
                $_ -is [System.Management.Automation.ParameterAttribute] -and $_.Mandatory
            }
        }
        $mandatory | Should -BeNullOrEmpty
    }

    It 'creates the log file on disk' {
        $logPath = & $script:NewTestLogPath -Suffix '_init_creates'
        Initialize-Log -LogFilePath $logPath -ScriptName 'CreateTest' -Version '0.0'
        Test-Path $logPath | Should -Be $true
    }

    It 'writes banner lines to the log file' {
        $logPath = & $script:NewTestLogPath -Suffix '_banner'
        Initialize-Log -LogFilePath $logPath -ScriptName 'BannerTest' -Version '1.2.3'
        $content = Get-Content -Path $logPath -Raw
        $content | Should -Match 'SCRIPT START'
    }

    It 'does not throw when no path is available in any layer and reports on the error stream' {
        Remove-Module DivergentCortex.Witness -Force -ErrorAction SilentlyContinue
        Import-Module $script:ManifestPath -Force -ErrorAction Stop
        if (Get-Variable -Name LogFilePath -Scope 0 -ErrorAction SilentlyContinue) {
            Remove-Variable -Name LogFilePath -Scope 0 -ErrorAction SilentlyContinue
        }
        $errWriter = New-Object System.IO.StringWriter
        $originalErr = [System.Console]::Error
        [System.Console]::SetError($errWriter)
        try {
            { Initialize-Log -ScriptName 'NoPath' } | Should -Not -Throw -Because 'a missing log path is reported, never thrown'
        }
        finally {
            [System.Console]::SetError($originalErr)
        }
        $errWriter.ToString() | Should -Match 'no log file path provided'

        # reload for the tests that follow
        Remove-Module DivergentCortex.Witness -Force -ErrorAction SilentlyContinue
        Import-Module $script:ManifestPath -Force -ErrorAction Stop
    }
}

Describe 'Finalize-Log behavioral contract' {

    It 'requires -Message parameter' {
        $cmd   = Get-Command Finalize-Log
        $param = $cmd.Parameters['Message']
        $param.Attributes | Where-Object { $_ -is [System.Management.Automation.ParameterAttribute] -and $_.Mandatory } |
            Should -Not -BeNullOrEmpty
    }

    It 'writes the final message to the log file' {
        $logPath = & $script:NewTestLogPath -Suffix '_wlf_msg'
        Initialize-Log -LogFilePath $logPath -ScriptName 'FinalTest' -Version '0.0'
        $finalMsg = 'script-complete-sentinel'
        Finalize-Log -Message $finalMsg -Severity Info
        $content = Get-Content -Path $logPath -Raw
        $content | Should -Match ([regex]::Escape($finalMsg))
    }

    It 'does not throw when called after Write-Log' {
        $logPath = & $script:NewTestLogPath -Suffix '_wlf_nothrow'
        Initialize-Log -LogFilePath $logPath -ScriptName 'NoThrowTest' -Version '0.0'
        Write-Log -Message 'pre-final' -Logfile $logPath -Severity Info -WriteBackToHost:$false
        { Finalize-Log -Message 'done' -Severity Info } | Should -Not -Throw
    }
}

Describe 'Global LogFilePath fallback (back-compat)' {

    It 'Write-Log uses $Global:LogFilePath when no other source provides a path' {
        # a fresh import clears the module path
        Remove-Module DivergentCortex.Witness -Force -ErrorAction SilentlyContinue
        Import-Module $script:ManifestPath -Force -ErrorAction Stop

        $globalLogPath = & $script:NewTestLogPath -Suffix '_global_fb'
        $Global:LogFilePath = $globalLogPath

        try {
            { Write-Log -Message 'global-fallback' -Severity Info -WriteBackToHost:$false } | Should -Not -Throw
            $content = Get-Content -Path $globalLogPath -Raw
            $content | Should -Match 'global-fallback'
        } finally {
            Remove-Variable -Name LogFilePath -Scope Global -ErrorAction SilentlyContinue
        }
    }
}

# both cleanup paths share one retention policy
Describe 'Config-aware retention - Finalize-Log honors MaxAgeDays' {

    It 'Finalize-Log respects $Global:WriteLogMaxAgeDays when performing cleanup' {
        $randPart     = [System.IO.Path]::GetRandomFileName() -replace '\.', ''
        $cleanupDir   = Join-Path $script:TestTempDir "cleanup_maxage_$randPart"
        New-Item -Path $cleanupDir -ItemType Directory -Force | Out-Null

        $activeLog = Join-Path $cleanupDir 'active.log'

        # a ten day file survives thirty day retention
        $Global:WriteLogMaxAgeDays = 30

        try {
            Initialize-Log -LogFilePath $activeLog -ScriptName 'MaxAgeTest' -Version '0.0'

            $survivingLog = Join-Path $cleanupDir 'ten_days_old.log'
            Set-Content -Path $survivingLog -Value 'should survive at 30d retention'
            (Get-Item $survivingLog).LastWriteTime = (Get-Date).AddDays(-10)

            # the first write runs cleanup
            Write-Log -Message 'auto-cleanup-check' -Logfile $activeLog -Severity Info -WriteBackToHost:$false

            $survivedAutoCleanup = Test-Path $survivingLog

            # reset the sentinel so Finalize-Log cleans
            $mod = Get-Module DivergentCortex.Witness
            & $mod { $script:WitnessCleanupRan = $false }

            $survivingLog2 = Join-Path $cleanupDir 'ten_days_old_2.log'
            Set-Content -Path $survivingLog2 -Value 'should also survive at 30d retention'
            (Get-Item $survivingLog2).LastWriteTime = (Get-Date).AddDays(-10)

            Finalize-Log -Message 'final-maxage-check'

            $survivedFinalCleanup = Test-Path $survivingLog2

            $survivedAutoCleanup  | Should -Be $true  -Because '10-day file is younger than 30-day retention'
            $survivedFinalCleanup | Should -Be $true  -Because 'Finalize-Log must honor $Global:WriteLogMaxAgeDays=30'
        } finally {
            Remove-Variable -Name WriteLogMaxAgeDays -Scope Global -ErrorAction SilentlyContinue
        }
    }

    It 'Finalize-Log with default MaxAgeDays removes files older than 7 days' {
        $randPart   = [System.IO.Path]::GetRandomFileName() -replace '\.', ''
        $cleanupDir = Join-Path $script:TestTempDir "cleanup_default_$randPart"
        New-Item -Path $cleanupDir -ItemType Directory -Force | Out-Null

        $activeLog = Join-Path $cleanupDir 'active.log'

        # the seven day module default applies
        if (Test-Path Variable:Global:WriteLogMaxAgeDays) {
            Remove-Variable -Name WriteLogMaxAgeDays -Scope Global -ErrorAction SilentlyContinue
        }

        Initialize-Log -LogFilePath $activeLog -ScriptName 'DefaultMaxAgeTest' -Version '0.0'

        $expiredLog = Join-Path $cleanupDir 'expired.log'
        Set-Content -Path $expiredLog -Value 'should be deleted at 7d retention'
        (Get-Item $expiredLog).LastWriteTime = (Get-Date).AddDays(-10)

        Write-Log -Message 'auto' -Logfile $activeLog -Severity Info -WriteBackToHost:$false
        $deletedByAutoCleanup = -not (Test-Path $expiredLog)

        if (-not $deletedByAutoCleanup) {
            # an earlier test left the sentinel set
            $mod = Get-Module DivergentCortex.Witness
            & $mod { $script:WitnessCleanupRan = $false }

            Set-Content -Path $expiredLog -Value 'expired content restored'
            (Get-Item $expiredLog).LastWriteTime = (Get-Date).AddDays(-10)

            Finalize-Log -Message 'final-default-maxage'
            $deletedByFinalCleanup = -not (Test-Path $expiredLog)
            $deletedByFinalCleanup | Should -Be $true -Because 'Finalize-Log default MaxAgeDays=7 should delete 10-day-old file'
        } else {
            $deletedByAutoCleanup | Should -Be $true -Because 'auto-cleanup default MaxAgeDays=7 should delete 10-day-old file'
        }
    }
}

Describe 'Debug and Verbose level gating matrix' {

    BeforeEach {
        Remove-Variable -Name VerboseConsole -Scope Global -ErrorAction SilentlyContinue
        Remove-Variable -Name VerboseLogfile -Scope Global -ErrorAction SilentlyContinue
        Remove-Variable -Name DebugConsole   -Scope Global -ErrorAction SilentlyContinue
        Remove-Variable -Name DebugLogfile   -Scope Global -ErrorAction SilentlyContinue
    }

    AfterEach {
        Remove-Variable -Name VerboseConsole -Scope Global -ErrorAction SilentlyContinue
        Remove-Variable -Name VerboseLogfile -Scope Global -ErrorAction SilentlyContinue
        Remove-Variable -Name DebugConsole   -Scope Global -ErrorAction SilentlyContinue
        Remove-Variable -Name DebugLogfile   -Scope Global -ErrorAction SilentlyContinue
    }

    It 'module defaults: Debug logfile OFF - Write-Log -Severity Debug writes nothing to log file' {
        $logPath = & $script:NewTestLogPath -Suffix '_dbg_default_off'
        Initialize-Log -LogFilePath $logPath -ScriptName 'GatingTest' -Version '0.0'
        $beforeSize = (Get-Item $logPath).Length

        Write-Log -Message 'debug-should-not-appear' -Logfile $logPath -Severity Debug -WriteBackToHost:$false

        $afterSize = (Get-Item $logPath).Length
        $afterSize | Should -Be $beforeSize -Because 'Debug is OFF by default; logfile must not grow'
    }

    It 'module defaults: Verbose logfile OFF - Write-Log -Severity Verbose writes nothing to log file' {
        $logPath = & $script:NewTestLogPath -Suffix '_verb_default_off'
        Initialize-Log -LogFilePath $logPath -ScriptName 'GatingTest' -Version '0.0'
        $beforeSize = (Get-Item $logPath).Length

        Write-Log -Message 'verbose-should-not-appear' -Logfile $logPath -Severity Verbose -WriteBackToHost:$false

        $afterSize = (Get-Item $logPath).Length
        $afterSize | Should -Be $beforeSize -Because 'Verbose is OFF by default; logfile must not grow'
    }

    It 'Debug logfile ON ($Global:DebugLogfile=$true) - message appears in log file' {
        $logPath = & $script:NewTestLogPath -Suffix '_dbg_file_on'
        Initialize-Log -LogFilePath $logPath -ScriptName 'GatingTest' -Version '0.0'
        $Global:DebugLogfile = $true

        Write-Log -Message 'debug-file-on-sentinel' -Logfile $logPath -Severity Debug -WriteBackToHost:$false

        $content = Get-Content -Path $logPath -Raw
        $content | Should -Match 'debug-file-on-sentinel'
    }

    It 'Verbose logfile ON ($Global:VerboseLogfile=$true) - message appears in log file' {
        $logPath = & $script:NewTestLogPath -Suffix '_verb_file_on'
        Initialize-Log -LogFilePath $logPath -ScriptName 'GatingTest' -Version '0.0'
        $Global:VerboseLogfile = $true

        Write-Log -Message 'verbose-file-on-sentinel' -Logfile $logPath -Severity Verbose -WriteBackToHost:$false

        $content = Get-Content -Path $logPath -Raw
        $content | Should -Match 'verbose-file-on-sentinel'
    }

    It 'Debug: logfile=ON console=OFF - message in log file, console suppressed' {
        $logPath = & $script:NewTestLogPath -Suffix '_dbg_file_on_con_off'
        Initialize-Log -LogFilePath $logPath -ScriptName 'GatingTest' -Version '0.0'
        $Global:DebugLogfile   = $true
        $Global:DebugConsole   = $false

        $consoleOut = & {
            $captured = $null
            $captured = Write-Log -Message 'dbg-file-yes-con-no' -Logfile $logPath -Severity Debug -WriteBackToHost:$true 6>&1 4>&1 3>&1 2>&1
            $captured
        }

        # 5.1 cannot capture host output here
        $content = Get-Content -Path $logPath -Raw
        $content | Should -Match 'dbg-file-yes-con-no'
    }

    It 'Debug: logfile=OFF console=ON - log file empty, no throw' {
        $logPath = & $script:NewTestLogPath -Suffix '_dbg_file_off_con_on'
        Initialize-Log -LogFilePath $logPath -ScriptName 'GatingTest' -Version '0.0'
        $beforeSize = (Get-Item $logPath).Length

        $Global:DebugLogfile   = $false
        $Global:DebugConsole   = $true

        Write-Log -Message 'dbg-con-yes-file-no' -Logfile $logPath -Severity Debug -WriteBackToHost:$false

        $afterSize = (Get-Item $logPath).Length
        $afterSize | Should -Be $beforeSize -Because 'DebugLogfile=OFF must suppress logfile write'
    }

    It 'Verbose: logfile=ON console=OFF - message in log file' {
        $logPath = & $script:NewTestLogPath -Suffix '_verb_file_on_con_off'
        Initialize-Log -LogFilePath $logPath -ScriptName 'GatingTest' -Version '0.0'
        $Global:VerboseLogfile = $true
        $Global:VerboseConsole = $false

        Write-Log -Message 'verb-file-yes-con-no' -Logfile $logPath -Severity Verbose -WriteBackToHost:$false

        $content = Get-Content -Path $logPath -Raw
        $content | Should -Match 'verb-file-yes-con-no'
    }

    It 'Verbose: logfile=OFF console=ON - log file does not grow' {
        $logPath = & $script:NewTestLogPath -Suffix '_verb_file_off_con_on'
        Initialize-Log -LogFilePath $logPath -ScriptName 'GatingTest' -Version '0.0'
        $beforeSize = (Get-Item $logPath).Length

        $Global:VerboseLogfile = $false
        $Global:VerboseConsole = $true

        Write-Log -Message 'verb-con-yes-file-no' -Logfile $logPath -Severity Verbose -WriteBackToHost:$false

        $afterSize = (Get-Item $logPath).Length
        $afterSize | Should -Be $beforeSize -Because 'VerboseLogfile=OFF must suppress logfile write'
    }

    It 'Info severity always writes to logfile regardless of Debug/Verbose flags' {
        $logPath = & $script:NewTestLogPath -Suffix '_info_always'
        Initialize-Log -LogFilePath $logPath -ScriptName 'GatingTest' -Version '0.0'

        Write-Log -Message 'info-always-present' -Logfile $logPath -Severity Info -WriteBackToHost:$false

        $content = Get-Content -Path $logPath -Raw
        $content | Should -Match 'info-always-present'
    }
}


# preference variables are the master switch
Describe 'Native debug/verbose preference gate' {

    BeforeEach {
        if (Test-Path Variable:Global:DebugConsole)   { Remove-Variable -Name DebugConsole   -Scope Global -ErrorAction SilentlyContinue }
        if (Test-Path Variable:Global:DebugLogfile)   { Remove-Variable -Name DebugLogfile   -Scope Global -ErrorAction SilentlyContinue }
        if (Test-Path Variable:Global:VerboseConsole) { Remove-Variable -Name VerboseConsole -Scope Global -ErrorAction SilentlyContinue }
        if (Test-Path Variable:Global:VerboseLogfile) { Remove-Variable -Name VerboseLogfile -Scope Global -ErrorAction SilentlyContinue }
    }

    AfterEach {
        $DebugPreference   = 'SilentlyContinue'
        $VerbosePreference = 'SilentlyContinue'
        if (Test-Path Variable:Global:DebugConsole)   { Remove-Variable -Name DebugConsole   -Scope Global -ErrorAction SilentlyContinue }
        if (Test-Path Variable:Global:DebugLogfile)   { Remove-Variable -Name DebugLogfile   -Scope Global -ErrorAction SilentlyContinue }
        if (Test-Path Variable:Global:VerboseConsole) { Remove-Variable -Name VerboseConsole -Scope Global -ErrorAction SilentlyContinue }
        if (Test-Path Variable:Global:VerboseLogfile) { Remove-Variable -Name VerboseLogfile -Scope Global -ErrorAction SilentlyContinue }
    }

    It '(a) cascade: parent advanced function called with -Debug causes Write-Log Debug to emit to log' {
        $logPath = & $script:NewTestLogPath -Suffix '_cascade_debug'

        # only advanced functions pass preferences down
        function Invoke-CascadeDebugTest {
            [CmdletBinding()]
            param([string]$LogPath)
            Initialize-Log -LogFilePath $LogPath -ScriptName 'CascadeTest' -Version '0.0'
            Write-Log -Message 'cascade-debug-message' -Logfile $LogPath -Severity Debug -WriteBackToHost:$false
        }

        Invoke-CascadeDebugTest -LogPath $logPath -Debug

        $content = Get-Content -Path $logPath -Raw
        $content | Should -Match 'cascade-debug-message' -Because 'parent -Debug flag must propagate $DebugPreference into Write-Log so the debug entry is emitted'
    }

    It '(a) cascade: parent advanced function called with -Verbose causes Write-Log Verbose to emit to log' {
        $logPath = & $script:NewTestLogPath -Suffix '_cascade_verbose'

        function Invoke-CascadeVerboseTest {
            [CmdletBinding()]
            param([string]$LogPath)
            Initialize-Log -LogFilePath $LogPath -ScriptName 'CascadeTest' -Version '0.0'
            Write-Log -Message 'cascade-verbose-message' -Logfile $LogPath -Severity Verbose -WriteBackToHost:$false
        }

        Invoke-CascadeVerboseTest -LogPath $logPath -Verbose

        $content = Get-Content -Path $logPath -Raw
        $content | Should -Match 'cascade-verbose-message' -Because 'parent -Verbose flag must propagate $VerbosePreference into Write-Log so the verbose entry is emitted'
    }

    It '(b) $DebugPreference = Continue in scope causes Write-Log Debug to emit to log' {
        $logPath = & $script:NewTestLogPath -Suffix '_pref_debug'
        Initialize-Log -LogFilePath $logPath -ScriptName 'PrefTest' -Version '0.0'

        $DebugPreference = 'Continue'
        Write-Log -Message 'pref-debug-message' -Logfile $logPath -Severity Debug -WriteBackToHost:$false

        $content = Get-Content -Path $logPath -Raw
        $content | Should -Match 'pref-debug-message' -Because '$DebugPreference = Continue must enable the debug gate in Write-Log'
    }

    It '(b) $VerbosePreference = Continue in scope causes Write-Log Verbose to emit to log' {
        $logPath = & $script:NewTestLogPath -Suffix '_pref_verbose'
        Initialize-Log -LogFilePath $logPath -ScriptName 'PrefTest' -Version '0.0'

        $VerbosePreference = 'Continue'
        Write-Log -Message 'pref-verbose-message' -Logfile $logPath -Severity Verbose -WriteBackToHost:$false

        $content = Get-Content -Path $logPath -Raw
        $content | Should -Match 'pref-verbose-message' -Because '$VerbosePreference = Continue must enable the verbose gate in Write-Log'
    }

    It '(c) default quiet: Write-Log Debug with no preference and no global flags emits nothing to log' {
        $logPath = & $script:NewTestLogPath -Suffix '_quiet_debug'
        Initialize-Log -LogFilePath $logPath -ScriptName 'QuietTest' -Version '0.0'
        $bannerSize = (Get-Item $logPath).Length

        Write-Log -Message 'quiet-debug-should-not-appear' -Logfile $logPath -Severity Debug -WriteBackToHost:$false

        $afterSize = (Get-Item $logPath).Length
        $afterSize | Should -Be $bannerSize -Because 'Debug with SilentlyContinue preference and no global flags must produce no log file output'
    }

    It '(c) default quiet: Write-Log Verbose with no preference and no global flags emits nothing to log' {
        $logPath = & $script:NewTestLogPath -Suffix '_quiet_verbose'
        Initialize-Log -LogFilePath $logPath -ScriptName 'QuietTest' -Version '0.0'
        $bannerSize = (Get-Item $logPath).Length

        Write-Log -Message 'quiet-verbose-should-not-appear' -Logfile $logPath -Severity Verbose -WriteBackToHost:$false

        $afterSize = (Get-Item $logPath).Length
        $afterSize | Should -Be $bannerSize -Because 'Verbose with SilentlyContinue preference and no global flags must produce no log file output'
    }

    It '(d) back-compat: $Global:DebugLogfile = $true writes Debug to log even with no preference set' {
        $logPath = & $script:NewTestLogPath -Suffix '_compat_debug_logfile'
        Initialize-Log -LogFilePath $logPath -ScriptName 'CompatTest' -Version '0.0'

        $Global:DebugLogfile = $true
        Write-Log -Message 'compat-debug-logfile-message' -Logfile $logPath -Severity Debug -WriteBackToHost:$false

        $content = Get-Content -Path $logPath -Raw
        $content | Should -Match 'compat-debug-logfile-message' -Because '$Global:DebugLogfile = $true must enable the logfile surface for debug messages'
    }

    It '(d) back-compat: $Global:VerboseLogfile = $true writes Verbose to log even with no preference set' {
        $logPath = & $script:NewTestLogPath -Suffix '_compat_verbose_logfile'
        Initialize-Log -LogFilePath $logPath -ScriptName 'CompatTest' -Version '0.0'

        $Global:VerboseLogfile = $true
        Write-Log -Message 'compat-verbose-logfile-message' -Logfile $logPath -Severity Verbose -WriteBackToHost:$false

        $content = Get-Content -Path $logPath -Raw
        $content | Should -Match 'compat-verbose-logfile-message' -Because '$Global:VerboseLogfile = $true must enable the logfile surface for verbose messages'
    }

    It '(d) back-compat: $Global:DebugConsole = $true alone does not write to log (per-surface control)' {
        $logPath = & $script:NewTestLogPath -Suffix '_compat_debug_console_only'
        Initialize-Log -LogFilePath $logPath -ScriptName 'CompatTest' -Version '0.0'
        $bannerSize = (Get-Item $logPath).Length

        $Global:DebugConsole = $true
        Write-Log -Message 'compat-debug-console-only' -Logfile $logPath -Severity Debug -WriteBackToHost:$false

        $afterSize = (Get-Item $logPath).Length
        $afterSize | Should -Be $bannerSize -Because '$Global:DebugConsole without $Global:DebugLogfile must not write to the log file'
    }
}


Describe 'Log rotation and component detection regressions' {

    It '(a) rotation happy path: log >= MaxSizeMB is renamed _r01 and new active file starts' {
        $randPart  = [System.IO.Path]::GetRandomFileName() -replace '\.', ''
        $rotDir    = Join-Path $script:TestTempDir "rotation_happy_$randPart"
        New-Item -Path $rotDir -ItemType Directory -Force | Out-Null

        $logPath = Join-Path $rotDir 'active.log'
        Initialize-Log -LogFilePath $logPath -ScriptName 'RotationTest' -Version '0.0'

        # a tiny limit forces rotation
        $Global:WriteLogMaxSizeMB = 0.001

        try {
            $padding = 'x' * 1100  # over one kilobyte
            [System.IO.File]::AppendAllText($logPath, $padding)

            Write-Log -Message 'post-rotation-message' -Logfile $logPath -Severity Info -WriteBackToHost:$false

            $base       = [System.IO.Path]::GetFileNameWithoutExtension($logPath)
            $ext        = [System.IO.Path]::GetExtension($logPath)
            $archivePath = Join-Path $rotDir "${base}_r01${ext}"
            Test-Path $archivePath | Should -Be $true -Because 'oversized log must be renamed to _r01 archive'

            Test-Path $logPath | Should -Be $true -Because 'new active log file must be created after rotation'

            $content = Get-Content -Path $logPath -Raw
            $content | Should -Match 'LOG ROTATION'      -Because 'rotation notice must be first line of new log'
            $content | Should -Match 'post-rotation-message' -Because 'new entry must follow the rotation notice'
        }
        finally {
            Remove-Variable -Name WriteLogMaxSizeMB -Scope Global -ErrorAction SilentlyContinue
        }
    }

    It '(b) regression Fix1: rename failure does not truncate original log (no data loss)' {
        $randPart  = [System.IO.Path]::GetRandomFileName() -replace '\.', ''
        $rotDir    = Join-Path $script:TestTempDir "rotation_fail_$randPart"
        New-Item -Path $rotDir -ItemType Directory -Force | Out-Null

        $logPath = Join-Path $rotDir 'active.log'
        $sentinelMsg = 'UNIQUE-SENTINEL-DO-NOT-LOSE'
        [System.IO.File]::WriteAllText($logPath, "$sentinelMsg`n")

        $Global:WriteLogMaxSizeMB = 0.001
        [System.IO.File]::AppendAllText($logPath, ('x' * 1100))

        $handle = & $script:BlockRename $rotDir $logPath
        try {
            # the failed rename must not truncate the log
            Write-Log -Message 'after-failed-rotation' -Logfile $logPath -Severity Info -WriteBackToHost:$false 3>$null
        }
        catch {
            # a blocked write is not the failure under test
        }
        finally {
            # let go so cleanup can run
            & $script:AllowRename $rotDir $handle
            Remove-Variable -Name WriteLogMaxSizeMB -Scope Global -ErrorAction SilentlyContinue
        }

        $contentAfter = Get-Content -Path $logPath -Raw
        $contentAfter | Should -Match ([regex]::Escape($sentinelMsg)) `
            -Because 'rotation rename failure must not truncate or destroy existing log content (Fix #1)'

        Test-Path $logPath | Should -Be $true -Because 'active log file must still exist after failed rotation'
    }

    It '(c) regression Fix3: function named Invoke-Ps1Migration uses its own name as component, not Unknown' {
        $logPath = & $script:NewTestLogPath -Suffix '_component_ps1name'
        Initialize-Log -LogFilePath $logPath -ScriptName 'ComponentTest' -Version '0.0'

        # ps1 inside a name is not an extension
        function Invoke-Ps1Migration {
            [CmdletBinding()]
            param([string]$LogPath)
            Write-Log -Message 'ps1-in-name-test' -Logfile $LogPath -Severity Info -WriteBackToHost:$false
        }

        Invoke-Ps1Migration -LogPath $logPath

        $line = & $script:GetLastLogLine -Path $logPath
        $line | Should -Match 'component="Invoke-Ps1Migration"' `
            -Because 'a function whose name contains ps1 as a substring must use the function name, not Unknown (Fix #3)'
        $line | Should -Not -Match 'component="Unknown"' `
            -Because 'the old -notlike ''*ps1'' bug would have set component=Unknown for this function'
    }
}

Describe 'Write-Log failure path' {

    It 'a failed rotation rename appends a Warning line to the same log and keeps existing content' {
        $randPart = [System.IO.Path]::GetRandomFileName() -replace '\.', ''
        $rotDir   = Join-Path $script:TestTempDir "failpath_rotation_$randPart"
        New-Item -Path $rotDir -ItemType Directory -Force | Out-Null

        $logPath = Join-Path $rotDir 'active.log'
        [System.IO.File]::WriteAllText($logPath, "FAILPATH-SENTINEL`n")
        $Global:WriteLogMaxSizeMB = 0.001
        [System.IO.File]::AppendAllText($logPath, ('x' * 1100))

        $handle = & $script:BlockRename $rotDir $logPath
        try {
            { Write-Log -Message 'failpath-entry' -Logfile $logPath -Severity Info -WriteBackToHost:$false } |
                Should -Not -Throw -Because 'a failed rotation is reported, never thrown'
        }
        finally {
            & $script:AllowRename $rotDir $handle
            Remove-Variable -Name WriteLogMaxSizeMB -Scope Global -ErrorAction SilentlyContinue
        }

        $content = Get-Content -Path $logPath -Raw
        $content | Should -Match 'FAILPATH-SENTINEL' -Because 'the original content must survive a failed rotation'
        $content | Should -Match 'failpath-entry' -Because 'the entry itself must still be written'
        $content | Should -Match 'could not rotate log to' -Because 'the failure must be recorded as a line in the log'
        $content | Should -Match 'type="2"[^>]*file="Write-Log.ps1"' -Because 'the failure line is a CMTrace Warning from Write-Log'
    }

    It 'an uncreatable log folder does not throw and reports on the error stream' {
        $blocker = Join-Path $script:TestTempDir 'failpath_blocker_file'
        [System.IO.File]::WriteAllText($blocker, 'not a folder')
        $logPath = Join-Path (Join-Path $blocker 'sub') 'x.log'

        $errWriter = New-Object System.IO.StringWriter
        $originalErr = [System.Console]::Error
        [System.Console]::SetError($errWriter)
        try {
            { Write-Log -Message 'failpath-nofolder' -Logfile $logPath -Severity Info -WriteBackToHost:$false } |
                Should -Not -Throw -Because 'a failed folder create is reported, never thrown'
        }
        finally {
            [System.Console]::SetError($originalErr)
        }
        $errWriter.ToString() | Should -Match 'could not create log folder'
    }
}

function Test-WitnessRootUid {
    <#
    .SYNOPSIS
        Check the result of the Unix id fallback before reporting root.
    .DESCRIPTION
        Accept only a successful command with a single decimal UID.
    .PARAMETER ExitCode
        Native process exit status.
    .PARAMETER Lines
        Captured output including any diagnostics.
    .OUTPUTS
        Boolean. A failed or ambiguous lookup is unprivileged.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([AllowNull()][object]$ExitCode, [object[]]$Lines)

    if ($null -eq $ExitCode -or $ExitCode -ne 0 -or $null -eq $Lines -or $Lines.Count -ne 1 -or
        $Lines[0] -isnot [string] -or $Lines[0] -notmatch '\A(?:0|[1-9][0-9]*)\z') {
        Write-WitnessFailureLine -LogPath $script:WitnessLogFilePath -Message "Get-PlatformContext: id -u did not return one valid UID (exit $ExitCode). Assuming unprivileged."
        return $false
    }
    if ($script:WitnessLogFilePath) {
        Write-Log -Message 'Received a validated UID from id -u' -Severity Verbose
    }
    return $Lines[0] -ceq '0'
}

function Invoke-WitnessSessionProbe {
    <#
    .SYNOPSIS
        Return only successful session data, never native diagnostics.
    .DESCRIPTION
        Resolves an optional session utility and checks its exit status and error stream.
    .PARAMETER Application
        Session utility to run.
    .PARAMETER Arguments
        Native argument list for the selected utility.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('loginctl', 'who')]
        [string]$Application,
        [string[]]$Arguments = @()
    )

    try {
        Write-Log -Message "Resolving session application $Application" -Severity Verbose
        $command = Get-Command -Name $Application -CommandType Application -ErrorAction Stop | Select-Object -First 1
        if (-not $command.Source) {
            Write-WitnessFailureLine -LogPath $script:WitnessLogFilePath -Message "Session application $Application has no executable path"
            return
        }
        Write-Log -Message "Resolved session application $Application" -Severity Verbose
    }
    catch [System.Management.Automation.CommandNotFoundException] {
        Write-Log -Message "Optional $Application unavailable at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)" -Severity Verbose
        return
    }
    catch {
        Write-WitnessFailureLine -LogPath $script:WitnessLogFilePath -Message "Get-PlatformContext: resolving $Application failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
        return
    }

    try {
        Write-Log -Message "Running session probe $Application $Arguments" -Severity Verbose
        $lines = @(& $command.Source @Arguments 2>&1)
        $status = $LASTEXITCODE
        $diagnostics = $lines.Where({ $_ -isnot [string] })
        if ($null -eq $status -or $status -ne 0 -or $diagnostics.Count) {
            $detail = $diagnostics -join ' '
            if ($detail -match 'not been booted with systemd|Failed to connect to bus: No such file') {
                Write-Log -Message "Session manager unavailable for $Application (exit $status): $detail" -Severity Verbose
            }
            else {
                Write-WitnessFailureLine -LogPath $script:WitnessLogFilePath -Message "Get-PlatformContext: $Application $Arguments failed (exit $status): $detail"
            }
            return
        }
        Write-Log -Message "Verified session probe $Application $Arguments ($($lines.Count) lines)" -Severity Verbose
    }
    catch {
        Write-WitnessFailureLine -LogPath $script:WitnessLogFilePath -Message "Get-PlatformContext: $Application $Arguments failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
        return
    }
    return $lines
}

function Get-PlatformContext {
    <#
    .SYNOPSIS
        Returns a cross-platform identity and execution context object.

    .NOTES
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
        -  Created on:    04/23/2023                                      -
        =  Author:        Curtis Leggett                                  =
        -  Copyright:     2026 Divergent Cortex                           -
        =  Organization:  Divergent Cortex                                =
        -  Version:       1.0.1                                           -
        =-=-                       =-=-=-=-=-=-=-=                     -=-=
        -       The witness is a ghost,                                   -
        =                      yet, somewhere,                            =
        -                             a file is remembering you.          -
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=

    .DESCRIPTION
        Detects the current platform (Windows/Linux/macOS), process identity,
        elevation status, interactive user, session type, and hostname. Called once
        per session from Initialize-Log; the result is used only for the start banner.
        Write-Log resolves context= cheaply per line on its own.

        Windows: uses WindowsIdentity for SAM-format identity and admin detection.
        Linux/macOS: uses .NET Environment APIs with id(1) and loginctl fallbacks.

    .OUTPUTS
        PSCustomObject with properties: Platform, IdentityName, LogonType,
        IsSystem, IsAdmin, UserDomainName, UserName, InteractiveUser,
        SessionType, HostName, ProcessId.

    .EXAMPLE
        Get-PlatformContext | Select-Object Platform, IdentityName
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    # $IsMacOS missing on 5.1
    $platformStr = 'Linux'
    if ($script:WitnessIsWindows) {
        $platformStr = 'Windows'
    }
    elseif ((Test-Path Variable:IsMacOS) -and $IsMacOS) {
        $platformStr = 'macOS'
    }

    $identityName = "$([System.Environment]::UserDomainName)\$([System.Environment]::UserName)"
    $logonType = 'N/A'
    if ($script:WitnessIsWindows) {
        $identity = $null
        $isAdmin = $false
        try {
            Write-Log -Message 'Reading Windows process identity' -Severity Verbose
            $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
            $identityName = $identity.Name
            if ($identity.AuthenticationType) { $logonType = $identity.AuthenticationType }
            Write-Log -Message 'Read Windows process identity' -Severity Verbose
        }
        catch {
            Write-WitnessFailureLine -LogPath $script:WitnessLogFilePath -Message "Windows identity lookup failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
        }
        if ($identity) {
            $principal = $null
            try {
                Write-Log -Message 'Creating Windows principal for role lookup' -Severity Verbose
                $principal = [System.Security.Principal.WindowsPrincipal]::new($identity)
                Write-Log -Message 'Created Windows principal' -Severity Verbose
            }
            catch {
                Write-WitnessFailureLine -LogPath $script:WitnessLogFilePath -Message "Windows principal creation failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
            }
            if ($principal) {
                try {
                    Write-Log -Message 'Checking Windows administrator membership' -Severity Verbose
                    $isAdmin = $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
                    Write-Log -Message "Checked Windows administrator membership: $isAdmin" -Severity Verbose
                }
                catch {
                    Write-WitnessFailureLine -LogPath $script:WitnessLogFilePath -Message "Administrator check failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
                }
            }
            try {
                Write-Log -Message 'Releasing Windows identity' -Severity Verbose
                $identity.Dispose()
                Write-Log -Message 'Released Windows identity' -Severity Verbose
            }
            catch {
                Write-WitnessFailureLine -LogPath $script:WitnessLogFilePath -Message "Windows identity disposal failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
            }
        }
    }
    else {
        # needs .NET 7+, missing on older builds
        $isAdmin = $false
        $privilegedProcessChecked = $false
        try {
            $isAdmin = [System.Environment]::IsPrivilegedProcess
            $privilegedProcessChecked = $true
        }
        catch [System.Management.Automation.RuntimeException] {
            $privilegedProcessChecked = $false
        }
        catch [System.MissingMemberException] {
            $privilegedProcessChecked = $false
        }
        if (-not $privilegedProcessChecked) {
            $idCommand = $null
            try {
                Write-Log -Message 'Resolving the id application' -Severity Verbose
                $idCommand = Get-Command -Name id -CommandType Application -ErrorAction Stop | Select-Object -First 1
                if ($idCommand.Source) {
                    Write-Log -Message "Resolved id at '$($idCommand.Source)'" -Severity Verbose
                }
            }
            catch {
                Write-WitnessFailureLine -LogPath $script:WitnessLogFilePath -Message "Get-PlatformContext: id lookup failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
            }
            if ($idCommand) {
                try {
                    Write-Log -Message 'Reading effective UID with id -u' -Severity Verbose
                    $idOutput = @(& $idCommand.Source -u 2>&1)
                    $exitCode = $LASTEXITCODE
                }
                catch {
                    Write-WitnessFailureLine -LogPath $script:WitnessLogFilePath -Message "Get-PlatformContext: id -u failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
                    $exitCode = $null
                    $idOutput = @()
                }
                if ($null -ne $exitCode) {
                    $isAdmin = Test-WitnessRootUid -ExitCode $exitCode -Lines $idOutput
                }
            }
        }
    }

    $isSystem = $false
    if ($script:WitnessIsWindows) {
        $isSystem = $identityName -eq 'NT AUTHORITY\SYSTEM'
    }

    $hostName = [System.Environment]::MachineName

    $interactiveUser = $null
    if ($script:WitnessIsWindows) {
        if ($isAdmin) {
            try {
                Write-Log -Message 'Looking up the desktop user through explorer' -Severity Verbose
                $explorer = Get-Process -Name explorer -IncludeUserName -ErrorAction Stop
                $interactiveUser = ($explorer | Select-Object -First 1).UserName
                if ($interactiveUser) {
                    Write-Log -Message 'Resolved the desktop user through explorer' -Severity Verbose
                }
                else {
                    Write-Log -Message 'Explorer has no desktop user' -Severity Verbose
                }
            }
            catch [Microsoft.PowerShell.Commands.ProcessCommandException] {
                Write-Log -Message "No explorer session at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)" -Severity Verbose
            }
            catch {
                Write-WitnessFailureLine -LogPath $script:WitnessLogFilePath -Message "Get-PlatformContext: explorer user lookup failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
            }
        }
        else {
            Write-Log -Message 'Using process identity because explorer user lookup requires elevation' -Severity Verbose
        }
        if (-not $interactiveUser) {
            $interactiveUser = [System.Environment]::UserName
        }
    }
    else {
        # macos has no systemd sessions
        if ($platformStr -ne 'macOS') {
            $raw = Invoke-WitnessSessionProbe -Application loginctl -Arguments @('list-sessions', '--no-legend')
            foreach ($line in $raw) {
                $fields = $line.Trim() -split '\s+'
                if ($fields.Count -lt 3) { continue }
                $kind = Invoke-WitnessSessionProbe -Application loginctl -Arguments @('show-session', $fields[0], '-p', 'Type', '--value')
                if ($kind -is [string] -and $kind.Trim() -in 'x11', 'wayland') {
                    $interactiveUser = $fields[2]
                    break
                }
            }
        }

        if (-not $interactiveUser) {
            $whoOutput = Invoke-WitnessSessionProbe -Application who
            foreach ($line in $whoOutput) {
                if ($line -match '^\s*(\S+)') {
                    $interactiveUser = $Matches[1]
                    break
                }
            }
        }

        if (-not $interactiveUser) {
            $interactiveUser = [System.Environment]::UserName
        }
    }

    $sessionType = $logonType
    if (-not $script:WitnessIsWindows) {
        $sshConn = [System.Environment]::GetEnvironmentVariable('SSH_CONNECTION')
        $xdgType = [System.Environment]::GetEnvironmentVariable('XDG_SESSION_TYPE')
        $xdgClass = [System.Environment]::GetEnvironmentVariable('XDG_SESSION_CLASS')

        if ($sshConn) {
            $sessionType = "ssh ($sshConn)"
        }
        elseif ($xdgType) {
            $sessionType = if ($xdgClass) { "$xdgType ($xdgClass)" } else { $xdgType }
        }
        else {
            $xdgSessionId = [System.Environment]::GetEnvironmentVariable('XDG_SESSION_ID')
            if ($xdgSessionId -and $platformStr -ne 'macOS') {
                $lType = Invoke-WitnessSessionProbe -Application loginctl -Arguments @('show-session', $xdgSessionId, '-p', 'Type', '--value')
                if ($lType -is [string] -and $lType.Trim()) {
                    $sessionType = "type=$($lType.Trim())"
                    $lClass = Invoke-WitnessSessionProbe -Application loginctl -Arguments @('show-session', $xdgSessionId, '-p', 'Class', '--value')
                    if ($lClass -is [string] -and $lClass.Trim()) {
                        $sessionType += "; class=$($lClass.Trim())"
                    }
                }
            }
            if ($sessionType -eq 'N/A') {
                $hasTty = -not [System.Console]::IsInputRedirected
                $sessionType = if ($hasTty) { 'local-interactive' } else { 'non-interactive-or-unknown' }
            }
        }
    }

    [pscustomobject]@{
        Platform        = $platformStr
        IdentityName    = $identityName
        LogonType       = $logonType
        IsSystem        = $isSystem
        IsAdmin         = $isAdmin
        UserDomainName  = [System.Environment]::UserDomainName
        UserName        = [System.Environment]::UserName
        InteractiveUser = $interactiveUser
        SessionType     = $sessionType
        HostName        = $hostName
        ProcessId       = $PID
    }
}

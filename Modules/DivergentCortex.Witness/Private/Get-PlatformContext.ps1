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
    [OutputType([bool])]
    param($ExitCode, [object[]]$Lines)

    if ($null -eq $ExitCode -or $ExitCode -ne 0 -or $null -eq $Lines -or $Lines.Count -ne 1 -or
        $Lines[0] -isnot [string] -or $Lines[0] -notmatch '\A(?:0|[1-9][0-9]*)\z') {
        Write-WitnessFailureLine -Message "Get-PlatformContext: id -u did not return one valid UID (exit $ExitCode). Assuming unprivileged."
        return $false
    }
    return $Lines[0] -ceq '0'
}

function Invoke-WitnessSessionProbe {
    <#
    .SYNOPSIS
        Return only successful session data, never native diagnostics.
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
        $command = Get-Command -Name $Application -CommandType Application -ErrorAction Stop | Select-Object -First 1
    }
    catch {
        Write-WitnessFailureLine -LogPath $script:WitnessLogFilePath -Message "Get-PlatformContext: resolving $Application failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
        return
    }

    try {
        $lines = @(& $command.Source @Arguments 2>&1)
        $status = $LASTEXITCODE
    }
    catch {
        Write-WitnessFailureLine -LogPath $script:WitnessLogFilePath -Message "Get-PlatformContext: $Application $Arguments failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
        return
    }
    if ($null -eq $status -or $status -ne 0 -or $lines.Where({ $_ -isnot [string] }).Count) {
        Write-WitnessFailureLine -LogPath $script:WitnessLogFilePath -Message "Get-PlatformContext: $Application $Arguments returned diagnostics or failed (exit $status)"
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

    if ($script:WitnessIsWindows) {
        $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
        $identityName = $identity.Name
        $logonType = if ($identity.AuthenticationType) { $identity.AuthenticationType } else { 'N/A' }
    }
    else {
        $identity = $null
        $identityName = "$([System.Environment]::UserDomainName)\$([System.Environment]::UserName)"
        $logonType = 'N/A'
    }

    # id -u must never run on windows
    if ($script:WitnessIsWindows) {
        $principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
        $isAdmin = $principal.IsInRole(
            [System.Security.Principal.WindowsBuiltInRole]::Administrator
        )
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
            try {
                $idCommand = Get-Command -Name id -CommandType Application -ErrorAction Stop | Select-Object -First 1
                $idOutput = @(& $idCommand.Source -u 2>&1)
                $exitCode = $LASTEXITCODE
                $isAdmin = Test-WitnessRootUid -ExitCode $exitCode -Lines $idOutput
            }
            catch {
                Write-WitnessFailureLine -Message "Get-PlatformContext: id -u failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
                $isAdmin = $false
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
        try {
            $explorer = Get-Process explorer -IncludeUserName -ErrorAction Stop
            $interactiveUser = ($explorer | Select-Object -First 1).UserName
        }
        catch {
            Write-WitnessFailureLine -LogPath $script:WitnessLogFilePath -Message "Get-PlatformContext: explorer user lookup failed at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)"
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

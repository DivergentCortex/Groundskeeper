function Request-KeeperDriveAccess {
    <#
    .SYNOPSIS
        Ask before retrying a denied hardware read with administrator access.
    .NOTES
        #  /====================================================================\
        #  |                                                                    |
        #  |   .---.     G R O U N D S K E E P E R                              |
        #  |   |___|                                                            |
        #  |     |       D I V E R G E N T   C O R T E X                        |
        #  |     |                                                              |
        #  |   .-^-.     Author     : Curtis Leggett                            |
        #  |   |   |     Copyright  : 2026 Divergent Cortex                     |
        #  |    \ /      License    : MIT                                       |
        #  |     V       Version    : See docs/CHANGELOG.md                     |
        #  |                                                                    |
        #  |====================================================================|
        #  |                                                                    |
        #  |         One man's preservation...                                  |
        #  |                       is another man's infestation.                |
        #  |                                                                    |
        #  \====================================================================/
    .DESCRIPTION
        Asks for consent, then lets the operating system handle sign-in. On Linux sudo
        checks the password on the terminal before any disk is opened. On Windows the UAC
        prompt appears when the elevated reader starts.
    .PARAMETER Operation
        Read-only action that needs access.
    .PARAMETER Device
        Detected disk identifiers.
    .OUTPUTS
        Success, Reason and Message. Message is plain text for the screen.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('SMART','Surface','Reliability','DiskLookup')][string]$Operation,
        [Parameter(Mandatory)][string[]]$Device
    )

    $target = $Device -join ', '
    $answer = [pscustomobject]@{ Success = $false; Reason = 'ElevationUnavailable'; Message = $null }
    $privilege = Get-KeeperPrivilege
    if ($privilege.Elevated) {
        $answer.Reason = 'AdministratorDenied'
        $answer.Message = "The system refused access to $target even for an administrator. Nothing was read, so this says nothing about the drive's condition."
        Write-Log "Already elevated and denied $Operation on '$target'" -Severity Warning
        return $answer
    }
    if (-not $privilege.Method) {
        $answer.Message = "Reading $target needs administrator access, and no supported way to ask for it was found. Nothing was read."
        Write-Log "No administrator prompt available for $Operation on '$target'" -Severity Warning
        return $answer
    }
    if ($WhatIfPreference -or -not (Test-KeeperInteractiveSession)) {
        $answer.Message = "Reading $target needs administrator access, and this session cannot ask for it. Nothing was read. Run the command again from an interactive terminal."
        Write-Log "Cannot prompt for administrator access in this session, $Operation on '$target' was not retried" -Severity Warning
        return $answer
    }
    $purpose = switch ($Operation) {
        'Surface' { 'read the whole drive' }
        'DiskLookup' { 'look up the drive' }
        default { 'read the health report' }
    }
    try {
        Write-Log "Your account cannot open $target directly. Groundskeeper can use $($privilege.Method) to $purpose. It only reads, and nothing else runs as administrator." -Severity Warning -WriteBackToHost $true
        $choice = Read-Host "Use $($privilege.Method) for this read? [y/N]" -ErrorAction Stop
        Write-Log "Received the $($privilege.Method) answer for $Operation on '$target'" -Severity Verbose
    }
    catch {
        $answer.Message = "Reading $target needs administrator access, and the question could not be shown. Nothing was read."
        Write-Log "Consent prompt failed for '$target': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $answer
    }
    if (([string]$choice).Trim() -notin 'y','yes') {
        $answer.Reason = 'ElevationDeclined'
        $answer.Message = "You chose not to use $($privilege.Method), so $target was not read. This says nothing about the drive's condition."
        Write-Log "$($privilege.Method) declined for $Operation on '$target'" -Severity Info
        return $answer
    }
    if ($privilege.Method -eq 'sudo' -and -not (Confirm-KeeperSudoAccess)) {
        $answer.Reason = 'ElevationFailed'
        $answer.Message = "sudo did not approve the request, so $target was not read. Check your password and that your account may use sudo. This says nothing about the drive's condition."
        Write-Log "sudo sign-in failed for $Operation on '$target'" -Severity Warning
        return $answer
    }
    $answer.Success = $true
    $answer.Reason = $null
    Write-Log "Approved $($privilege.Method) for $Operation on '$target'" -Severity Info
    return $answer
}
